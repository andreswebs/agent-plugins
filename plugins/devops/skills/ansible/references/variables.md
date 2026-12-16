# Variables

Variables are how playbooks become reusable. They also produce most of the "why is this value wrong" debugging time. The two things to understand: where to put a variable, and which definition wins when there are several.

## Where to define variables

| Location                         | When to use                                  | Precedence rank |
| -------------------------------- | -------------------------------------------- | --------------- |
| `group_vars/all.yml`             | Defaults that apply to every host            | Low             |
| `group_vars/<groupname>.yml`     | Defaults for a host group (`webservers.yml`) | Low-medium      |
| `host_vars/<hostname>.yml`       | Per-host overrides                           | Medium          |
| `vars:` block in playbook        | Values tied to a specific play               | Medium-high     |
| `vars_files:` in playbook        | External file with play-specific values      | Medium-high     |
| `roles/<name>/defaults/main.yml` | Role defaults — meant to be overridden       | Lowest          |
| `roles/<name>/vars/main.yml`     | Role internals — not meant to be overridden  | High            |
| `set_fact` mid-play              | Computed values, registered results          | Very high       |
| `-e "key=value"` on command line | Forced overrides for a single run            | Highest         |

The full precedence list has 22 levels. Almost no one keeps it in their head. **The only rule worth memorizing: `-e` extra vars beat everything else.** When a variable has an unexpected value, check for `-e` first.

For the full hierarchy when you genuinely need it (e.g., role defaults vs group vars vs play vars producing contradictory values), the order from lowest to highest is roughly: command-line options → role defaults → inventory file vars → inventory `group_vars/all` → playbook `group_vars/all` → inventory `group_vars/*` → playbook `group_vars/*` → inventory file host vars → inventory `host_vars/*` → playbook `host_vars/*` → host facts and cached set_facts → play vars → play vars_prompt → play vars_files → role vars → block vars → task vars → include_vars → set_facts → role/include params → extra vars.

## Project layout for variables

The pattern that scales:

```
project/
├── ansible.cfg
├── inventory
├── group_vars/
│   ├── all.yml          # shared across all groups
│   ├── webservers.yml
│   └── databases.yml
├── host_vars/
│   └── special-host.yml # only when one host needs a different value
└── playbook.yml
```

Put one variable definition in the _highest-level_ location that makes sense: if every host needs it, `group_vars/all.yml`. If only webservers need it, `group_vars/webservers.yml`. Defining the same variable in multiple places isn't wrong, but you'll end up debugging precedence — keep it singular when you can.

## Data types

YAML data types are what Ansible variables can hold:

```yaml
# Strings
username: admin
greeting: "Hello, World!" # quote if it contains ': ' or starts with special chars

# Numbers
http_port: 80
timeout: 30.5

# Booleans
debug_mode: true
ssl_enabled: false

# Lists
packages:
  - nginx
  - vim
  - git

# Dictionaries (maps)
user:
  name: john
  uid: 1001
  groups: [wheel, docker]

# Nested
database:
  primary:
    host: db1.example.com
    port: 5432
  replica:
    host: db2.example.com
    port: 5432
```

## Accessing variables

```yaml
# Simple
"User is {{ username }}"

# List access (zero-indexed)
"{{ packages[0] }}"          # nginx

# Dict access — both syntaxes work
"{{ user.name }}"            # dot notation
"{{ user['name'] }}"         # bracket notation

# Nested
"{{ database.primary.host }}"

# With default (use this whenever the variable might not be defined)
"{{ optional_var | default('fallback') }}"

# Default with strict — fail loudly if undefined
"{{ required_var | mandatory }}"
```

Prefer `default('fallback')` over assuming a variable is defined. Undefined variable errors at deep-render time produce ugly tracebacks; `default()` either supplies a sane value or makes the fallback obvious.

## Registered variables

`register:` captures task output for later use. The result is a dict with a stable structure:

```yaml
- name: Run a command
  ansible.builtin.shell: "hostname"
  register: hostname_result

- name: Use the result
  ansible.builtin.debug:
    msg: "Host is {{ hostname_result.stdout }}"
```

Useful fields on the registered result:

- `changed` — did the task modify state?
- `failed` — did the task fail (after `ignore_errors` or `failed_when`)?
- `rc` — return code from `command`/`shell`/`script`
- `stdout`, `stdout_lines` — output as string and as list of lines
- `stderr`, `stderr_lines` — same for stderr
- `msg` — failure message if the task failed
- For `stat:`, `result.stat.exists`, `result.stat.size`, `result.stat.mode`, etc.

When a task runs in a loop, registered results live under `.results`:

```yaml
- name: Check multiple files
  ansible.builtin.stat:
    path: "{{ item }}"
  loop:
    - /etc/passwd
    - /etc/shadow
  register: files

- name: Report on each
  ansible.builtin.debug:
    msg: "{{ item.item }} exists: {{ item.stat.exists }}"
  loop: "{{ files.results }}"
```

## Facts

Facts are variables Ansible gathers automatically by running the `setup` module at the start of each play. Access them via `ansible_facts['key']` — this is the only form that will keep working. The legacy top-level `ansible_<key>` injection (e.g. `ansible_distribution`) is deprecated and slated for removal in ansible-core 2.24; running a play that reads it triggers a `INJECT_FACTS_AS_VARS` deprecation warning. Set `inject_facts_as_vars = False` in `ansible.cfg` to opt into the new behavior now and catch any remaining usages immediately.

Note that `inventory_hostname`, `ansible_host`, `ansible_user`, `ansible_port`, `ansible_connection`, etc. are **inventory/connection variables** (set in inventory or `host_vars`), not facts gathered by the `setup` module — they are unaffected by the deprecation and keep their existing names.

Useful facts:

- `ansible_facts['os_family']` — `Debian`, `RedHat`, `Darwin`, `Suse`, etc. Use for OS-conditional tasks.
- `ansible_facts['distribution']` and `['distribution_version']` — `Ubuntu` / `22.04`.
- `ansible_facts['architecture']` — `x86_64`, `arm64`, `aarch64`.
- `ansible_facts['hostname']` and `['fqdn']`.
- `ansible_facts['default_ipv4']['address']` — primary IP.
- `ansible_facts['memtotal_mb']` and `['processor_cores']` — for capacity-based decisions.
- `ansible_facts['date_time']['iso8601']` — current time on the target, useful for timestamps.

If fact gathering is expensive or unnecessary, disable it:

```yaml
- hosts: all
  gather_facts: no
  tasks: ...
```

You can still gather facts on demand with the `setup` module, optionally filtered to a subset:

```yaml
- name: Get just memory facts
  ansible.builtin.setup:
    filter: "ansible_memory_*"
```

Or enable smart caching in `ansible.cfg` so facts are reused between plays:

```ini
[defaults]
gathering = smart
fact_caching = jsonfile
fact_caching_connection = /tmp/ansible_facts
fact_caching_timeout = 86400
```

## Conditionals using variables

`when:` clauses are Jinja2 expressions, but **without** the `{{ }}` braces:

```yaml
- name: Install Apache on RedHat
  ansible.builtin.package:
    name: httpd
  when: ansible_facts['os_family'] == "RedHat"

# Multiple conditions — list form is implicit AND
- name: Install only on production webservers
  ansible.builtin.package:
    name: nginx
  when:
    - "'webservers' in group_names"
    - environment == "production"

# OR explicitly
when: ansible_facts['os_family'] == "Debian" or ansible_facts['os_family'] == "Ubuntu"
```

Don't wrap conditions in `{{ }}` — `when: "{{ x }}"` works only by accident and breaks in ways that are hard to diagnose.

## Common mistakes

- **Defining the same variable in multiple places** and then debugging which one wins. Pick one location per variable; use overrides sparingly.
- **Forgetting `default()`** on optional variables. Add it everywhere a variable might not be set.
- **Reading the legacy `ansible_<key>` form in newer playbooks.** Deprecated; removal scheduled for ansible-core 2.24. Use `ansible_facts['key']` and set `inject_facts_as_vars = False` in `ansible.cfg` to silence the warning and prevent regressions.
- **Mixing `vars:` and `vars_files:` for related values.** If a play needs five related variables, put them in one file.
- **Storing secrets in `group_vars/` unencrypted.** Use `ansible-vault encrypt` on the file, then run with `--ask-vault-pass` or `--vault-password-file`.
