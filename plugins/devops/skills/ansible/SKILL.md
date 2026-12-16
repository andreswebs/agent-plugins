---
name: ansible
description: Write, debug, convert, and harden Ansible playbooks, roles, and inventory for production. Use when authoring playbooks or roles, when migrating shell scripts to Ansible, when a play fails (UNREACHABLE, permission denied, MODULE FAILURE, undefined variable, YAML errors), when designing variable layouts or handler chains, when setting up linting (ansible-lint, yamllint) or role/playbook testing (Molecule, idempotence checks), when wiring Ansible into CI (GitHub Actions, GitLab CI, pre-commit), when structuring multi-environment projects, or when handling secrets with Ansible Vault. Use whenever a task involves the `ansible`, `ansible-playbook`, `ansible-inventory`, `ansible-galaxy`, `ansible-lint`, `ansible-vault`, or `molecule` commands, or files like `ansible.cfg`, `inventory`, `requirements.yml`, `.ansible-lint`, `molecule.yml`, or anything under `roles/`, `group_vars/`, `host_vars/`, or `molecule/`.
---

# Ansible

Ansible is declarative: you describe the desired end state, and Ansible converges the system toward it. The most common way agents go wrong here is by treating it imperatively — wrapping `shell` commands in tasks, ignoring idempotency, restarting services on every run. The single test that catches this: **run the playbook twice in a row. The second run must report `changed=0`.** If it doesn't, the task is wrong, not Ansible.

This skill has two operating modes. Read the one that matches the current situation.

## Interactive Mode — Working with a human in chat

The human is present, will answer questions, and will run commands themselves. Optimize for **showing the smallest correct step, then waiting for confirmation**. Ansible failures are usually environment-specific (which SSH key, which sudo config, which OS) and humans answer these faster than any amount of probing.

Default workflow:

1.  **Understand the environment before writing anything.** Ask about: how many hosts, IP/hostnames, SSH user and key path, password or key auth, sudo with or without password, OS family per host, what they're trying to automate. Skip questions whose answers are already in the conversation. One round of questions, not many.
2.  **Set up the minimum project structure**, share it, and stop. The human runs it. Minimum is `ansible.cfg` + `inventory` + a single playbook. No `group_vars/`, no `roles/`, no `requirements.yml` until there's a reason.
3.  **Test connectivity before writing any tasks.** `ansible all -m ping`. If that fails, debugging that comes before everything else — without a working connection, no playbook will run. See `references/debugging.md`.
4.  **Add tasks one at a time**, with `--check --diff` between each addition. The human runs, reports back, then the next task gets added. This is slower per turn but much faster overall because errors stay isolated to the task that introduced them.
5.  **Verify idempotency at the end.** Run the playbook a second time. `changed=0` confirms correctness. Anything still changing on the second run is a task that should be rewritten — usually because it's using `shell`/`command` without `creates:`/`changed_when:`.

Things to surface proactively rather than wait to be asked:

- If the human is using `become: yes` without configuring sudo, mention `--ask-become-pass` early — this is the most common silent failure.
- If they're targeting macOS/local, mention `ansible_connection=local` and the explicit Python interpreter path — fact gathering on macOS is fragile otherwise.
- If they paste a shell script and ask for "an Ansible version," **don't** translate line-by-line. Read `references/conversion.md` and rewrite as state declarations.

## Non-interactive Mode — Working autonomously (long-running agent)

No human in the loop, or the human is asynchronous and won't answer mid-task. Optimize for **completing the work end-to-end with strong self-verification**. Mistakes that would have surfaced through human feedback in interactive mode must now surface through validation steps the agent runs itself.

Default workflow:

1.  **Inspect the environment from artifacts**, not by asking. Read `ansible.cfg`, `inventory`, and any existing `roles/` or `group_vars/`. `ansible-inventory --list` and `ansible-inventory --graph` reveal what the layout actually parses to (different from what the files look like). `ansible-config dump --only-changed` shows the effective config. If facts are needed, `ansible <host> -m setup` is the source of truth.
2.  **Plan before writing.** List the tasks needed, the modules each will use (FQCN — `ansible.builtin.copy`, not `copy`), the variables to extract, and the handlers that any task should notify. Cross-check the module list against `references/modules.md` if any choice is non-obvious.
3.  **Write with check mode in mind.** Every task should be safe to run under `--check`. Avoid `shell` and `command` where a real module exists; when unavoidable, set `creates:`, `removes:`, or `changed_when:` so check mode behaves correctly. See `references/conversion.md` for the command→module mapping.
4.  **Run the validation ladder** in this exact order:
    - `ansible-playbook --syntax-check playbook.yml` — catches YAML and structure errors instantly.
    - `ansible-playbook --check --diff playbook.yml` — shows what would change. Read the diff; if a task reports `changed` on data that should already be correct, the task is non-idempotent.
    - `ansible-playbook playbook.yml` — actual run.
    - `ansible-playbook playbook.yml` (again) — must report `changed=0` for every task. **Don't skip this step.** This is the only reliable check that the playbook is idempotent.
5.  **If a step in the ladder fails**, diagnose using `references/debugging.md` before changing the playbook. The fix is usually narrower than the first instinct suggests — most failures point at a single task, not at a design problem.

When working autonomously, the failure mode to watch for: **assuming a task succeeded because the module call returned without error.** Always read the registered output or use a separate verification task (e.g., `stat:` after `file:`, `command: nginx -t` after a config template) when something downstream depends on the state being correct.

## When to load the references

The body of this skill stays small on purpose. Load reference files only when the situation calls for them — the agent decides based on the task, not by reading everything up front.

| Situation                                                                                                                                                         | Read                            |
| ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------- |
| Picking a module for a task (apt vs package vs shell, file vs copy vs template, etc.)                                                                             | `references/modules.md`         |
| Variable not resolving, or unclear which definition wins                                                                                                          | `references/variables.md`       |
| Need a task to trigger a restart/reload only when something changed                                                                                               | `references/handlers.md`        |
| A task is failing and you need to keep going, or you need custom `failed_when`/`changed_when` logic                                                               | `references/errors.md`          |
| Building or organizing a role; deciding between `roles:`, `import_role`, `include_role`                                                                           | `references/roles.md`           |
| `UNREACHABLE`, permission denied, sudo password, undefined variable, YAML parse error, slow runs                                                                  | `references/debugging.md`       |
| Translating a shell script, Dockerfile RUN block, or manual procedure into Ansible                                                                                | `references/conversion.md`      |
| Multi-environment layout, project-local `ansible.cfg`, `requirements.yml` pinning, Vault secrets, drift detection                                                 | `references/production.md`      |
| Setting up `ansible-lint`/`yamllint`, Molecule scenarios, GitHub Actions or GitLab CI, pre-commit hooks, multi-OS test matrices                                   | `references/testing.md`         |
| Looking up a specific `ansible-lint` flag, config option, env var, rule ID, or which rules a profile adds; navigating the official docs                           | `references/ansible-lint.md`    |
| Looking up a specific `yamllint` flag, config key, rule and its options, inline directive, or preset (`default`/`relaxed`) contents; navigating the official docs | `references/yaml-lint.md`       |
| Targeting Windows hosts: WinRM/psrp/SSH connection setup, FQCN module namespaces, Windows fact differences, reboot/wait patterns, PowerShell output parsing       | `references/windows.md`         |
| Picking a Windows-specific module (services, features, users, registry, choco, DSC, disks, env, timezone, ACLs, updates)                                          | `references/windows-modules.md` |

The references are independent — each one is meant to be readable on its own without loading the others.

## Gotchas

These are environment-specific facts that defy reasonable assumptions. Most agent mistakes here come from not knowing one of these.

- **Always use FQCN.** Write `ansible.builtin.copy`, not `copy`. Short names still resolve, but they collide with collections and produce confusing failures when collections are installed alongside the builtins. The cost is a few extra characters; the benefit is no ambiguity.
- **`shell` and `command` are not idempotent by default.** They report `changed: true` every run unless you set `creates:`, `removes:`, or `changed_when:`. A playbook full of `shell` tasks will never pass the second-run check.
- **`become: yes` without password configuration fails silently in unhelpful ways.** The error is "Missing sudo password" but the cause is the sudoers config on the target. Either configure `NOPASSWD` or use `--ask-become-pass`.
- **`host_key_checking = False` is fine in dev and dangerous in production.** Set it `False` for fast iteration in a lab; turn it `True` for any environment where MITM matters.
- **Handlers run at the end of the play, once, regardless of how many times they're notified.** This is correct, not a bug. If you need a handler to fire mid-play, use `meta: flush_handlers`.
- **Variable precedence has 22 levels, but only one rule matters in practice: `-e` extra vars beat everything.** When debugging a "why is this variable wrong" problem, check for extra vars first. Full precedence: `references/variables.md`.
- **`gather_facts` runs the `setup` module on every host at play start.** On large inventories this is slow and often unnecessary. Set `gather_facts: no` when you don't need facts, or use `gathering = smart` in `ansible.cfg` to cache between plays.
- **Templates render with Jinja2; `when:` clauses are already Jinja2.** Don't wrap `when:` conditions in `{{ }}` — `when: my_var == "x"` is right, `when: "{{ my_var }}" == "x"` is wrong and will sometimes appear to work by accident.
- **YAML is whitespace-sensitive and tabs break it.** Two-space indent, no tabs, ever. Quote any value containing `: ` (colon-space) or it will be parsed as a key.
- **`ansible-lint` has six cumulative profiles (`min`→`production`).** Starting at `production` on an existing codebase produces hundreds of violations and the team will skip-list everything to make CI green, defeating the point. Start at `basic` or `moderate` and ratchet up. Details in `references/testing.md`.
- **Molecule no longer runs `ansible-lint` internally.** Pre-2024 guides show a `lint:` block in `molecule.yml`; that section was removed. Lint and Molecule are now separate CI steps.
- **Containers without systemd silently break service tests.** A role with `ansible.builtin.service: state=started` against vanilla `ubuntu:24.04` hangs because there's no PID 1 to talk to. Use `geerlingguy/docker-<distro>-ansible` images for Molecule, or accept that service tests need a VM driver.
- **Encrypting the file the secret lives in works but makes the file opaque to `grep`.** The canonical pattern is the **vars/vault split**: keep variable _names_ in plaintext (`group_vars/all/vars.yml`) and reference them as `"{{ vault_<name> }}"`, with the actual values in an encrypted `vault.yml`. See `references/production.md`.
- **`stdout_callback = yaml` no longer works out of the box.** That setting used to load the `community.general.yaml` callback, which was removed in `community.general` 12.0.0. The built-in replacement (ansible-core 2.13+) is `stdout_callback = default` plus `result_format = yaml` — same output, no collection dependency.
- **Windows hosts need a different connection plugin, module namespace, and fact layout.** Don't try to use SSH + `ansible.builtin.*` on Windows. Load `references/windows.md` _before_ writing any Windows task — the connectivity prerequisites (pywinrm/pypsrp install on the controller, `ansible_connection: winrm` or `psrp`, transport selection) trip up more agents than the modules themselves. Older blogs/examples use short names (`win_service`, `win_shell`); modern code uses FQCN (`ansible.windows.win_service`, `chocolatey.chocolatey.win_chocolatey`). `win_shell` / `win_command` are no more idempotent than their Linux counterparts — pair with `creates:` / `changed_when:`.
- **Top-level `ansible_<fact>` variables are deprecated for removal in ansible-core 2.24.** Use `ansible_facts['<fact>']` instead (e.g. `ansible_facts['distribution']`, not `ansible_distribution`). To force the new behavior project-wide and catch any remaining usages, set `inject_facts_as_vars = False` in `ansible.cfg`. Note: `inventory_hostname` and `ansible_host` are inventory/magic vars, not facts — those keep their existing names.

## Minimum viable project layout

When starting from scratch, this is the smallest correct structure. Don't add directories until they're earning their keep.

```
project/
├── ansible.cfg          # minimum: inventory path, host_key_checking, stdout_callback
├── inventory            # INI or YAML; start with one group
└── playbook.yml         # single file is fine until it grows
```

Add `group_vars/`, `host_vars/`, `roles/`, and `requirements.yml` when there's a concrete reason — a second group, a host-specific override, a piece of automation worth extracting, a third-party collection. Premature structure is a common drag on Ansible projects.

A minimal `ansible.cfg` for development:

```ini
[defaults]
inventory = ./inventory
host_key_checking = False
stdout_callback = default
result_format = yaml
inject_facts_as_vars = False

[privilege_escalation]
become = True
become_method = sudo
```

A minimal playbook skeleton:

```yaml
---
- name: Description of what this does
  hosts: all
  tasks:
    - name: Specific task description
      ansible.builtin.debug:
        msg: "Starting"
```

For anything beyond this, the reference files have the patterns.

## Going to production

The minimum-viable layout above is for getting a project off the ground — one environment, one operator, no secrets. The moment any of these change, the layout needs to change with it:

- A **second environment** appears (staging, prod, lab) and people start using `--limit` to keep tasks off the wrong hosts. Promote to per-environment inventory directories.
- **Secrets** start showing up in `-e` flags or plaintext files. Migrate to Ansible Vault with the vars/vault split.
- A **third-party role or collection** is being installed manually. Pin it in `requirements.yml` before someone else can't reproduce the run.
- **More than one person** is running the playbooks. Switch to project-local `roles_path` / `collections_paths` so dependencies aren't shared with `~/.ansible/`.

When any of these triggers fire, read `references/production.md`. It covers the canonical per-environment layout, project-local `ansible.cfg`, `requirements.yml` pinning, the vars/vault split, and the operational guardrails (`--check --diff`, `serial:`, drift detection) that separate "the playbook ran" from "the change was safe."

Once the layout is production-shaped, the next gate is automated quality. `references/testing.md` covers the three layers:

1.  **Lint** — `yamllint` for YAML, `ansible-lint` for Ansible semantics; cheapest tier, runs in seconds.
2.  **Molecule** — role/playbook testing with the full lifecycle (`create → converge → idempotence → verify → destroy`) against a matrix of distros.
3.  **CI** — GitHub Actions or GitLab CI pipelines that gate every push on lint + Molecule.

The order is deliberate: lint before tests, tests before CI. Skipping the first two and going straight to CI produces a green pipeline that doesn't catch anything.
