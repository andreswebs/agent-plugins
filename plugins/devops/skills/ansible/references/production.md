# Production layout

The minimum-viable layout in `SKILL.md` is for getting a project off the ground — one inventory, one playbook, one `ansible.cfg`. The production layout exists to solve a different problem: **keeping environments separate, making secrets safe, and pinning dependencies so a run today reproduces tomorrow.** Reach for this when the project has more than one environment, more than one operator, or any secret that must not leak into the wrong shell history.

## When to migrate from minimum-viable to production

Promote the project when any of these become true:

- A second environment exists (staging, prod, lab) and the team is using `--limit` to avoid running staging tasks against prod hosts. That's a workaround; separate inventories is the fix.
- Secrets are being passed via `-e` or kept in plaintext files. Vault now.
- A third-party role or collection is being installed manually rather than from a `requirements.yml`. Pin it now, before someone else can't reproduce the run.
- More than one person is running the playbooks. Project-local roles/collections paths prevent "works for me, fails for you."

Don't migrate the layout prophylactically. Premature structure is one of the most common drags on an Ansible project — empty `group_vars/` directories and unused `meta/main.yml` files train the agent (and humans) to ignore the layout instead of trusting it.

## The canonical per-environment layout

```
project/
├── ansible.cfg                     # project-local (see below)
├── requirements.yml                # pinned role + collection deps
├── site.yml                        # master playbook; imports tier playbooks
├── webservers.yml                  # tier-specific playbook
├── dbservers.yml
│
├── inventories/
│   ├── production/
│   │   ├── hosts                   # static INI/YAML, or dynamic inventory plugin
│   │   ├── group_vars/
│   │   │   ├── all/
│   │   │   │   ├── vars.yml        # plain (greppable) — references vault names
│   │   │   │   └── vault.yml       # ansible-vault encrypted
│   │   │   └── webservers.yml
│   │   └── host_vars/
│   │       └── web-prod-01.yml
│   └── staging/
│       └── ...                     # mirror structure; smaller scale is fine
│
├── roles/                          # project-local roles (installed by requirements.yml)
├── collections/                    # project-local collections (same)
└── group_vars/                     # only when group_vars apply across ALL inventories
                                    # — usually you want them per-inventory instead
```

Run with `-i inventories/production` or `-i inventories/staging`. **Never** keep both in one file: the moment a single host accidentally lands in the wrong group, the playbook will run against production when you meant staging.

## Project-local `ansible.cfg`

The default Ansible behavior is to install roles and collections into `~/.ansible/roles/` and `~/.ansible/collections/` — global paths shared across every project on the machine. For anything beyond a personal project, override this so each project owns its dependencies:

```ini
[defaults]
inventory          = ./inventories/production
roles_path         = ./roles
collections_paths  = ./collections
host_key_checking  = True
stdout_callback    = default
result_format      = yaml          # built-in replacement for the removed community.general.yaml callback
inject_facts_as_vars = False       # forces ansible_facts['x'] form; legacy ansible_x removal lands in 2.24
forks              = 25
gathering          = smart
retry_files_enabled = False

[privilege_escalation]
become            = True
become_method     = sudo

[ssh_connection]
pipelining        = True             # ~2x faster on most setups; needs `requiretty` off in sudoers
control_path_dir  = ~/.ansible/cp     # explicit; default path can exceed 100-char unix socket limit
```

Two non-obvious settings:

- `host_key_checking = True` for production. The `False` shortcut from the dev config silently disables MITM protection — fine for an ephemeral lab, dangerous for prod.
- `pipelining = True` is the cheapest performance win available. It only requires that the target's sudoers config doesn't set `requiretty`. Most modern distros are fine.

## `requirements.yml` — pin everything

Single file, both kinds of deps:

```yaml
---
roles:
  - name: geerlingguy.docker
    version: "7.4.2" # exact tag, not "latest"
  - name: geerlingguy.nginx
    version: "3.2.0"
  - src: https://github.com/example/internal-role.git
    name: internal-role
    version: "v1.4.0" # tag or commit SHA

collections:
  - name: community.general
    version: "10.7.0"
  - name: ansible.posix
    version: "2.0.0"
```

Install with:

```bash
ansible-galaxy install -r requirements.yml --force      # roles + collections, both
```

Pinning is what makes a playbook reproducible. Floating versions ("latest", no version at all) eventually break a run for a reason that has nothing to do with the playbook itself, and the cause is hard to spot because the YAML hasn't changed.

## Ansible Vault — the vars/vault split

The naive way to handle secrets is to encrypt the file the secret lives in. That works, but it makes the file opaque to `grep`, code review, and quick "what value did we set for X" questions. The canonical workaround is the **vars/vault split**: keep names in plain view, keep values encrypted, and let Ansible glue them together at runtime.

```yaml
# inventories/production/group_vars/all/vars.yml  (plaintext, committed as-is)
db_password: "{{ vault_db_password }}"
api_token: "{{ vault_api_token }}"
admin_email: "ops@example.com"
```

```yaml
# inventories/production/group_vars/all/vault.yml  (ansible-vault encrypted)
vault_db_password: "real-secret-here"
vault_api_token: "another-real-secret"
```

Now `grep -r db_password inventories/` finds the reference even though the value is encrypted. The naming convention (`vault_<name>` in the vault file, `<name>` in the plain file) is a community norm worth following — it makes the indirection obvious to anyone reading the playbook.

Operational details:

- **One vault password per environment.** A developer with access to staging vault must not be able to decrypt production vault. Configure `vault_identity_list` in `ansible.cfg`:

  ```ini
  [defaults]
  vault_identity_list = prod@~/.vault/prod_pass, staging@~/.vault/staging_pass
  ```

  Then label the files with the right identity: `ansible-vault encrypt --encrypt-vault-id prod vault.yml`.

- **Edit, don't decrypt-and-re-encrypt.** `ansible-vault edit vault.yml` opens an encrypted file in your editor and re-encrypts on save. `ansible-vault decrypt` leaves a plaintext file lying around — bad for muscle memory and dangerous on shared workstations.

- **In CI**, get the vault password from the CI's secret store, never from a file in the repo. GitHub Actions / GitLab CI both support file-typed secrets that materialize a temporary file at runtime; point `--vault-password-file` at that path.

- **`no_log: true`** on any task that templates a vault value into its arguments. The module call appears in verbose output and in the play recap; `no_log` suppresses both.

## Operational guardrails

These are the flags and patterns that separate "the playbook ran" from "the change was safe."

- **`--check --diff` before every production apply.** `--check` reports what would change; `--diff` shows the textual diff of templated files. Reading the diff before applying catches more bugs than any other single habit. Watch for tasks that report `changed` in check mode on data that should already be correct — those tasks are non-idempotent.
- **`--limit`** to scope a run to a single host or group during change windows. Pair with `serial:` (below) for fleet rollouts.
- **`serial: N`** at the play level to batch fleet rollouts: `serial: "20%"` for percentage-based, `serial: [1, 5, 20]` for ramp-up. Combine with `max_fail_percentage` so a few failures abort the rollout instead of cascading across the fleet.
- **`any_errors_fatal: true`** for plays where partial success is worse than no success (database migrations, certificate rotation).
- **Drift detection.** Schedule a check-mode run of `site.yml` against production hourly/daily; alert if any task reports `changed`. Most "mystery configuration" incidents are someone editing a file by hand and forgetting to update the role. Drift detection catches this within one cycle.
- **Tag aggressively.** `--tags config` to push only config-file updates without touching package installs. `--skip-tags packages` for fast iterations. Roles should tag tasks consistently — see `roles.md` for the tagging conventions that compose well.

## Production-specific gotchas

- **Don't set `host_key_checking = False` in production**, even temporarily. It silently disables MITM protection. If host keys are wrong, fix them with `ssh-keyscan` and `known_hosts`, don't disable the check.
- **`ansible.cfg` is searched in a specific order:** `ANSIBLE_CONFIG` env var → `./ansible.cfg` → `~/.ansible.cfg` → `/etc/ansible/ansible.cfg`. The project-local file wins over the user-global one only if the playbook is run from the project directory. CI runners sometimes invoke `ansible-playbook` from a different cwd — explicitly `cd` into the project root, or set `ANSIBLE_CONFIG`.
- **`vault_identity_list` order matters.** Ansible tries identities in list order and uses the first one whose password decrypts the file. If two identities have the same password (don't do this), you get nondeterministic behavior.
- **`gathering = smart` in `ansible.cfg`** caches facts between plays within a single run, but **does not** persist across runs by default. For real fact caching across runs, configure a `fact_caching` plugin (jsonfile, redis, memcached). On large inventories this can shave minutes off every run.
- **`forks` is shared across the whole play**, not per group. Setting `forks = 50` and then running against 10 hosts costs no extra; running against 500 with the default `forks = 5` is needlessly slow. Match `forks` to the fleet size.
- **Project-local roles only resolve when `roles_path` is set in the cfg the playbook finds.** If `ansible.cfg` is in the cwd but the user runs `ansible-playbook /abs/path/to/site.yml` from elsewhere, the cfg isn't found and roles resolve to the global path. Either run from the project root or set `ANSIBLE_CONFIG`.

## When ready, go to testing

A production-grade layout without tests is half done. Once the project structure is in place, move to `references/testing.md` for lint, Molecule, and CI wiring — those are the gates that keep the layout from rotting over time.
