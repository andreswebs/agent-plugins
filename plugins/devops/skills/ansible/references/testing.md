# Testing, linting, and CI

Ansible is declarative, which is great when it works and confusing when it doesn't. The whole point of testing is to convert "did the play succeed?" (which is what the exit code tells you) into "did the play converge on the right state, and would it still converge if anything around it changed?" — questions the exit code doesn't answer. Three layers, cheapest first:

1.  **Lint** — runs in seconds, no infrastructure. Catches FQCN, idempotency anti-patterns, deprecated modules, naming, security smells. Run on every save.
2.  **Molecule** — spins up a container, runs the role, checks idempotence, runs assertions. Catches "the role works" / "the role doesn't break the OS" issues. Runs in seconds-to-minutes per scenario.
3.  **CI** — runs lint + Molecule on every push, against a matrix of distros. Catches "broke on Rocky 9 but not Ubuntu 24.04" issues.

You don't need all three on day one. Get lint clean first; then add Molecule for the roles you change most often; then wire CI once the local feedback loop is solid.

## Layer 1 — Two-tool linting

Two linters, two concerns. **Don't pick one over the other**; they're complementary.

### yamllint — YAML formatting

Catches: indentation drift, trailing whitespace, missing document start, tabs, inconsistent line endings, line length. Pure YAML concerns, nothing Ansible-specific.

This section is the opinionated workflow — what to install, the Ansible-tuned `.yamllint`, how to wire it into pre-commit and CI. For exhaustive lookups (every CLI flag, every config key, the full rule list with options, inline directive syntax, the `default` and `relaxed` preset contents, and a map of the official documentation), see `references/yaml-lint.md`.

```bash
pip install yamllint
yamllint .
```

Minimal `.yamllint` (the defaults are a bit strict for Ansible):

```yaml
---
extends: default
rules:
  line-length:
    max: 160 # Ansible tasks naturally get long; 80 is unrealistic
  truthy:
    allowed-values: ["true", "false", "yes", "no"] # yes/no is idiomatic in Ansible
  comments:
    min-spaces-from-content: 1
  braces:
    max-spaces-inside: 1 # Jinja `{{ var }}` needs the spaces
ignore: |
  .cache/
  .venv/
  collections/
  roles/                    # Galaxy-installed roles; don't lint other people's code
```

### ansible-lint — Ansible semantics

Catches: short-name module calls (`copy:` instead of `ansible.builtin.copy:`), `shell` where a module exists, missing `changed_when`/`creates`, unnamed tasks, deprecated modules, `loop` vs `with_items`, security smells (passwords on the command line), and dozens more. The single highest-value quality tool for Ansible.

This section is the opinionated workflow — what to install, which profile to start at, how to wire it into pre-commit and CI. For exhaustive lookups (every CLI flag, every config option, every env var, the rules each profile adds, the ignore-file format, and a map of the official documentation), see `references/ansible-lint.md`.

```bash
pip install ansible-lint
ansible-lint                # auto-detects playbooks/roles in cwd
ansible-lint --fix          # auto-fix YAML formatting + a subset of rules
```

#### Profiles — pick the right strictness

ansible-lint groups rules into six **cumulative** profiles. Each extends the previous:

| Profile      | What it adds                                                      | When to use                              |
| ------------ | ----------------------------------------------------------------- | ---------------------------------------- |
| `min`        | Only what would prevent Ansible from loading the file at all      | Brand-new legacy import                  |
| `basic`      | Common coding issues, standard style                              | First real pass on an existing codebase  |
| `moderate`   | Readability and maintainability (naming, casing)                  | **Sensible default for active projects** |
| `safety`     | Non-deterministic patterns, security smells                       | Anything touching prod                   |
| `shared`     | Galaxy metadata requirements for publishable roles                | Publishing to Galaxy                     |
| `production` | Strictest; required for AAP (Ansible Automation Platform) content | Mission-critical, mature codebase        |

**Adoption strategy: don't start at `production`.** Existing codebases will produce hundreds of violations and the team will skip-list everything to make CI green — defeating the point. Start at `basic` or `moderate`, fix violations as a one-time cleanup, then ratchet up. Weeks, not minutes.

`.ansible-lint`:

```yaml
---
profile: moderate # ratchet up over time

exclude_paths:
  - .cache/
  - .venv/
  - collections/
  - roles/ # Galaxy-installed roles

skip_list:
  - yaml[line-length] # owned by yamllint; don't double-lint

# Enable opt-in rules that aren't in any profile by default
enable_list:
  - no-log-password
  - no-same-owner

use_default_rules: true
```

Skip rules sparingly. Every entry in `skip_list` is a class of bug you're choosing not to catch. When you must skip a rule for a single task, prefer the inline form so the skip is local and reviewable:

**`mock_roles` for self-contained role repos.** When the repo _is_ the role (typical Galaxy layout — `tasks/`, `handlers/`, `meta/` at the repo root, no enclosing `roles/` directory), ansible-lint runs from the repo root and can't resolve any `role: <name>` reference inside `molecule/default/converge.yml`. CI fails with `syntax-check[specific]: The role 'X' was not found in: ...`. Locally Molecule sets `ANSIBLE_ROLES_PATH` so it works there, but the lint step doesn't get that. Fix: declare the role as mocked in `.ansible-lint`:

```yaml
mock_roles:
  - <role-name> # the bare name used in converge.yml
```

ansible-lint then satisfies the reference without trying to load the role from disk. The role's own tasks/handlers are still fully linted — only the syntax-check of the Molecule playbook is shortcut.

**Pair `mock_roles` with `offline: true` when the repo has a `requirements.yml` with role entries.** Ansible-lint's prerun calls `ansible-galaxy role install -r requirements.yml --roles-path .ansible/roles` and, in some configurations, runs it twice — the second invocation fails with `the specified role X appears to already exist. Use --force to replace it.` because `ansible-galaxy role install` doesn't pass `--force` by default. Since `mock_roles` already satisfies the role references for lint purposes, the install isn't actually needed; turn it off:

```yaml
offline: true
mock_roles:
  - andreswebs.docker
```

Molecule still installs the dep role from `requirements.yml` in its own `dependency` stage, so dev/test paths are unaffected.

```yaml
- name: Tail a log
  ansible.builtin.shell: tail -n 100 /var/log/app.log
  changed_when: false
  # noqa: command-instead-of-module
```

## Layer 2 — Molecule

[Molecule](https://github.com/ansible/molecule) is Ansible's canonical role-and-playbook testing framework. It's an Ansible-native project (under the `ansible/` GitHub org) and is part of Red Hat's Ansible Automation Platform developer preview. Molecule supports **only the latest two major Ansible versions** (N / N−1) — if the project pins to an older version, Molecule may not be the right tool.

### Install

```bash
pip install molecule molecule-plugins[docker]      # or [podman]
pip install ansible-lint                            # Molecule does NOT bundle this anymore
pip install pytest-testinfra                        # only if writing testinfra tests
```

The lint omission is a recent gotcha — older guides show Molecule running `ansible-lint` internally as part of `molecule test`. That step was removed; lint is now a separate invocation in CI alongside Molecule.

### Initialize a scenario

For a new role:

```bash
molecule init role my_role --driver-name docker
```

For an existing role:

```bash
cd roles/my_role
molecule init scenario --driver-name docker
```

Result:

```
roles/my_role/molecule/
└── default/
    ├── molecule.yml      # driver, platforms, provisioner, verifier
    ├── converge.yml      # play that includes the role under test
    └── verify.yml        # assertions (or use testinfra Python tests in tests/)
```

### Lifecycle

```bash
molecule create        # spin up test instances
molecule converge      # apply role/playbook
molecule idempotence   # run converge again — fails if any task reports changed
molecule verify        # run assertions
molecule destroy       # tear down
molecule test          # full sequence: create → converge → idempotence → verify → destroy
molecule login         # shell into the test instance for debugging
```

During development, run individual stages (`create`, `converge`, repeat `converge` as you edit) and only run the full `test` cycle before committing. Each full cycle rebuilds the test container.

### Drivers — pick docker or podman

- **`docker`** — fastest, most CI-friendly. Default choice unless there's a reason.
- **`podman`** — rootless-friendly; Red Hat's preferred driver. Good when the CI environment is RHEL-flavored or doesn't have a Docker daemon.
- **`delegated`** — Molecule's default; lets you point at any pre-provisioned host. Use for testing against real cloud VMs.

For the container image, **use `geerlingguy/docker-<distro>-ansible`**. Jeff Geerling maintains these explicitly for Ansible testing — they include systemd, Python, and Ansible's runtime deps pre-installed. Vanilla `ubuntu:24.04` mostly works for simple roles but fails on anything that exercises systemd (services, timers, mounts).

### A working `molecule.yml`

```yaml
---
dependency:
  name: galaxy
driver:
  name: docker
platforms:
  - name: instance-ubuntu-2404
    image: geerlingguy/docker-ubuntu2404-ansible:latest
    pre_build_image: true # skip rebuilding; faster CI
    command: /sbin/init
    volumes:
      - /sys/fs/cgroup:/sys/fs/cgroup:rw
    cgroupns_mode: host
    privileged: true # required for systemd inside the container
provisioner:
  name: ansible
  env:
    ANSIBLE_ROLES_PATH: "${MOLECULE_PROJECT_DIRECTORY}/.."
  config_options:
    defaults:
      stdout_callback: default
      result_format: yaml
      callbacks_enabled: profile_tasks
verifier:
  name: ansible # use ansible.builtin.assert in verify.yml
scenario:
  test_sequence: # trim unused steps to silence warnings
    - destroy
    - syntax
    - create
    - converge
    - idempotence
    - verify
    - destroy
```

The `cgroup` + `privileged` + `/sbin/init` triplet is what makes systemd work inside the container. Without it, `ansible.builtin.service` calls hang.

`ANSIBLE_ROLES_PATH: "${MOLECULE_PROJECT_DIRECTORY}/.."` makes the role discoverable by its bare directory name from `converge.yml` (`role: <rolename>`). Without it, the role under test isn't on the search path and you get `The role 'X' was not found`. Use the bare name when developing locally — referencing the Galaxy name (`namespace.rolename`) instead resolves to any installed copy in `~/.ansible/roles/`, which silently shadows your edits.

The `scenario.test_sequence` trim removes the `dependency`, `cleanup`, `prepare`, and `side_effect` stages — each emits a `Missing ...` warning when the corresponding file doesn't exist. Add them back to the sequence as you create the files.

### `verify.yml` patterns

Use `ansible.builtin.assert` for assertions — it produces clear pass/fail output that Molecule integrates with:

```yaml
---
- name: Verify
  hosts: all
  gather_facts: false
  tasks:
    - name: Check service is running
      ansible.builtin.service_facts:

    - name: Assert nginx is running and enabled
      ansible.builtin.assert:
        that:
          - ansible_facts.services['nginx.service'].state == 'running'
          - ansible_facts.services['nginx.service'].status == 'enabled'
        fail_msg: "nginx is not running or not enabled at boot"

    - name: Hit the health endpoint
      ansible.builtin.uri:
        url: http://localhost/health
        status_code: 200
        return_content: true
      register: health

    - name: Assert health body
      ansible.builtin.assert:
        that:
          - health.content == 'ok'
```

For deeper system checks (file modes, ports listening, kernel parameters), pytest with testinfra is the more powerful option. Use it when assertions in YAML get repetitive or when you need to compose checks programmatically.

### Multi-OS testing

Two ways to test against multiple distros. **Prefer the CI matrix.**

The matrix approach uses an env var in `molecule.yml`:

```yaml
platforms:
  - name: instance
    image: "geerlingguy/docker-${MOLECULE_DISTRO:-ubuntu2404}-ansible:latest"
    # ... rest of platform config
```

Then the CI sets `MOLECULE_DISTRO` per matrix cell. This keeps one scenario, one place to debug failures, and lets each CI cell run in parallel. Embedding multiple platforms inside one `molecule.yml` works too, but runs them sequentially and makes it harder to isolate "broke on Rocky 9" from other failures.

## Layer 3 — CI

### GitHub Actions

A two-job pipeline: lint runs in seconds (gate cheaply), then Molecule runs against a matrix of distros.

```yaml
name: CI
on:
  push: { branches: [main] }
  pull_request: { branches: [main] }

jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: { python-version: "3.12" }
      - run: pip install ansible-core ansible-lint yamllint
      - run: yamllint .
      - run: ansible-lint .

  molecule:
    runs-on: ubuntu-latest
    needs: lint
    strategy:
      matrix:
        distro: [ubuntu2404, debian12, rockylinux9]
      fail-fast: false # don't kill other distros when one fails
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: { python-version: "3.12" }
      - run: pip install ansible-core molecule molecule-plugins[docker]
      - run: molecule test
        working-directory: roles/my_role
        env:
          MOLECULE_DISTRO: ${{ matrix.distro }}
          PY_COLORS: "1"
          ANSIBLE_FORCE_COLOR: "1"
```

### GitLab CI

Same shape, GitLab syntax. Note the docker-in-docker setup for the test stage — Molecule needs to talk to a Docker daemon to start containers, and the daemon has to run somewhere.

```yaml
stages: [lint, test]

lint:
  stage: lint
  image: python:3.12
  script:
    - pip install ansible-lint yamllint
    - yamllint .
    - ansible-lint

molecule:
  stage: test
  image: docker:24
  services:
    - docker:24-dind
  variables:
    DOCKER_HOST: tcp://docker:2375
    DOCKER_TLS_CERTDIR: ""
  before_script:
    - apk add --no-cache python3 py3-pip
    - pip install --break-system-packages molecule molecule-plugins[docker] ansible
  script:
    - cd roles/my_role && molecule test
  parallel:
    matrix:
      - MOLECULE_DISTRO: [ubuntu2404, debian12, rockylinux9]
```

## Pre-commit hooks

Pre-commit catches lint failures **before** they reach CI, which saves both the push cycle and the CI minutes. The ansible-lint project publishes an official hook:

```yaml
# .pre-commit-config.yaml
---
repos:
  - repo: https://github.com/adrienverge/yamllint.git
    rev: v1.35.1
    hooks:
      - id: yamllint
        args: [-c, .yamllint]

  - repo: https://github.com/ansible/ansible-lint
    rev: v25.0.0 # pin to a release tag, not main
    hooks:
      - id: ansible-lint
        additional_dependencies:
          - ansible-core>=2.17
```

Install once per repo: `pip install pre-commit && pre-commit install`. From then on, every `git commit` runs both linters on the changed files. To run against the whole repo (useful for one-time cleanup): `pre-commit run --all-files`.

## The idempotence test (independent of Molecule)

Molecule has `molecule idempotence` built in, but the underlying check works against any playbook with no infrastructure beyond what already exists:

```bash
ansible-playbook site.yml                # run 1 — converges
ansible-playbook site.yml                # run 2 — must report changed=0
```

If the second run reports `changed > 0`, the playbook is non-idempotent — there's a task that reports change unconditionally. **This single test catches more real bugs than any linter.** Run it on every meaningful change, even in a project that has full Molecule coverage. See `references/conversion.md` for the patterns that produce non-idempotent tasks and how to fix them.

## Testing-specific gotchas

- **Molecule no longer runs ansible-lint internally.** Older blog posts (pre-2024) show `lint:` blocks in `molecule.yml`. Those are obsolete — `molecule.yml` no longer has a `lint` section. Invoke `ansible-lint` separately in CI.
- **Containers without systemd silently fail service tests.** A role that runs `ansible.builtin.service: name=nginx state=started` against `ubuntu:24.04` (no init system) just hangs. Use `geerlingguy/docker-<distro>-ansible` images, or accept that service tests need a VM driver.
- **`molecule idempotence` only checks the role under test.** If the role calls another role via `import_role`/`include_role`, the included role's idempotence is also checked, but **only within the same scenario**. Cross-scenario interactions (role A leaves state that role B depends on) aren't covered — integration tests live higher up.
- **`pre_build_image: true` skips Molecule's "build a fresh image" step**, using whatever's already in the local Docker cache. CI runners start clean every time, so this is fine. On a laptop, `docker pull geerlingguy/docker-ubuntu2404-ansible:latest` occasionally to refresh.
- **`ansible-lint --fix` rewrites files in place.** Run it in a clean working tree so you can review the diff with `git diff` before committing. The auto-fix is good but not infallible — `--fix` has occasionally rewritten Jinja templates in ways that changed semantics on the next render.
- **`PY_COLORS=1` and `ANSIBLE_FORCE_COLOR=1` in CI** make the test logs readable. CI systems strip TTYs, which makes Ansible and Molecule default to colorless output; forcing color back on is worth the two env vars.
- **Molecule's galaxy `dependency` uses different option names for roles vs. collections.** A single `requirements.yml` containing both `roles:` and `collections:` sections will only get _collections_ installed if you set `dependency.options.requirements-file`. The role-install pass reads `dependency.options.role-file` (a different key) and silently falls back to looking for `requirements.yml` in the scenario directory when it's not set — emitting the misleading warning `Missing roles requirements file: requirements.yml` even when your unified file is present. Set both options pointing at the same file:
  ```yaml
  dependency:
    name: galaxy
    options:
      requirements-file: ${MOLECULE_PROJECT_DIRECTORY}/requirements.yml
      role-file: ${MOLECULE_PROJECT_DIRECTORY}/requirements.yml
  ```
- **`ANSIBLE_ROLES_PATH` replaces the default search path, not extends it.** Setting `ANSIBLE_ROLES_PATH: "${MOLECULE_PROJECT_DIRECTORY}/.."` drops `~/.ansible/roles` (and the other defaults) from the search path entirely. Roles installed there by `ansible-galaxy install` — including dep roles that Molecule's `dependency` stage installs from `requirements.yml` — become invisible, and `meta/main.yml` `dependencies:` resolution fails with `The role 'X' was not found in: ...` (with no `~/.ansible/roles` in the listed paths). Fix: include the default location explicitly, colon-separated:
  ```yaml
  env:
    ANSIBLE_ROLES_PATH: "${MOLECULE_PROJECT_DIRECTORY}/..:${HOME}/.ansible/roles"
  ```
- **Molecule's docker driver needs `community.docker` installed separately.** The driver's `create`/`destroy` playbooks call `community.docker.docker_container`, which is not bundled with `ansible-core`. Locally you usually have it from prior installs; CI runners don't. Error: `couldn't resolve module/action 'community.docker.docker_container'`. Declare it in a `requirements.yml` and install with `ansible-galaxy collection install -r requirements.yml` before `molecule test`. Point Molecule's galaxy dependency manager at the file with `dependency.options.requirements-file: ${MOLECULE_PROJECT_DIRECTORY}/requirements.yml` so local runs install it via the `dependency` stage too — by default Molecule looks in the scenario directory, not the role root.
- **Molecule's docker driver ignores `docker context`.** It uses the Python `docker` SDK, which only reads `DOCKER_HOST` (and the standard `/var/run/docker.sock`). On Rancher Desktop, Colima, Docker Desktop with a non-default context, or any rootless setup, `molecule create` fails with `Unable to contact the Docker daemon` even though `docker ps` works. Fix: `export DOCKER_HOST=unix://$HOME/.rd/docker.sock` (Rancher Desktop) or whatever `docker context ls` shows as the active endpoint.
- **`--break-system-packages`** is needed for `pip install` inside containers running Python 3.12+ on Debian/Ubuntu base images (PEP 668). Without it, pip refuses to install. Inside a CI container this is safe; on a developer workstation, use a venv instead.

## When to reach for what

- **Local lint pass on every save.** Use the editor's ansible-lint integration if it has one (most do); otherwise, `pre-commit` covers it at commit time.
- **Molecule for any role that lives longer than a sprint.** One-off playbooks usually don't need a Molecule scenario; reusable roles do.
- **CI for everything that gets merged to main.** Even a single-job lint pipeline is enough on day one. Add the Molecule matrix when the lint job is green.
- **Idempotence ladder for every change.** Doesn't need Molecule; `ansible-playbook` twice in a row is the test.

## Windows targets in testing

Testing Windows roles is meaningfully harder than Linux, mostly because Windows containers are heavy and the lightweight systemd-in-container trick that works on Linux has no equivalent.

### Lint

`ansible-lint` and `yamllint` work the same way on Windows playbooks/roles as on Linux ones — they're static checks of YAML and Ansible semantics, not of behavior. Same configs (`.ansible-lint`, `.yamllint`) apply; no Windows-specific tweaks needed.

If your role mixes Linux and Windows tasks (cross-platform role), prefer FQCN everywhere so lint can resolve modules from any collection. `ansible-lint` rule `fqcn` will catch missing FQCNs.

### Molecule

There's no good story for Molecule + Windows. The realistic options:

1.  **`molecule-vagrant` with a Windows box.** Slow (multi-minute boot), large (10–20 GB box image), but actually exercises the role against a real Windows VM. Use a stock `gusztavvargadr/windows-server` box (or similar) from Vagrant Cloud. Configure WinRM in the box's `Vagrantfile` shim. Realistic for one-off role validation, painful for CI.
2.  **Manual `ansible-playbook --check --diff` ladder against a real VM.** Skip Molecule. Spin up a Windows VM (Azure, AWS, Hyper-V, vSphere), point inventory at it, run the same ladder you'd run in interactive mode: `--syntax-check` → `--check --diff` → real run → real run again. This is what most Windows teams actually do.
3.  **Skip Molecule for Windows roles.** Cover them with integration tests in CI that spin up an ephemeral Windows VM (GitHub Actions has Windows runners; Azure Pipelines and GitLab CI both support Windows agents). This is more infrastructure than Molecule but produces a more honest signal.

Avoid: Windows containers for role testing. They exist (`mcr.microsoft.com/windows/servercore`, `mcr.microsoft.com/windows`) but require a Windows container host, can't run the full set of services a typical role configures (no Hyper-V, restricted networking), and the image churn breaks reproducibility.

### CI

GitHub Actions has Windows runners (`runs-on: windows-latest`). For a Windows-only role, run the lint job on `ubuntu-latest` (it's just YAML) and the integration job on `windows-latest`. Skip Molecule; use a direct `ansible-playbook` invocation against `localhost` with `ansible_connection: local` and the appropriate `ansible_shell_type: powershell`.

For a cross-platform role, run a matrix: lint once on Linux, then a per-OS integration job (Ubuntu container with systemd, Windows runner, etc.).

The cheapest realistic Windows CI setup:

```yaml
jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install ansible-lint yamllint
      - run: yamllint . && ansible-lint
  windows-converge:
    needs: [lint]
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - run: pip install ansible
      - run: ansible-playbook -i 'localhost,' -c local playbooks/converge.yml
      - run: ansible-playbook -i 'localhost,' -c local playbooks/converge.yml # idempotence check
```

For setup/connectivity layer, see `windows.md`.
