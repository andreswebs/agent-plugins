# Shell-to-Ansible conversion

The temptation when converting a shell script is to wrap every command in `ansible.builtin.shell`. That produces a "playbook" that runs the script imperatively — non-idempotent, fragile, and worse than just running the bash version. The real work of conversion is **rethinking each operation as a state declaration** rather than a command.

The litmus test: if running the converted playbook a second time reports `changed=0`, the conversion worked. If it reports changes on the second run, the conversion is incomplete — there's still imperative thinking lurking somewhere.

## Command → module mapping

Most shell operations correspond to a module that's already idempotent:

| Shell pattern                             | Ansible module                                                | Notes                                         |
| ----------------------------------------- | ------------------------------------------------------------- | --------------------------------------------- |
| `mkdir -p /path`                          | `ansible.builtin.file` with `state: directory`                | Creates parents automatically                 |
| `cp src dst`                              | `ansible.builtin.copy`                                        | For static files                              |
| `cp src dst` (with variable substitution) | `ansible.builtin.template`                                    | Source ends `.j2`; renders Jinja2             |
| `rm -rf /path`                            | `ansible.builtin.file` with `state: absent`                   | Works for files and directories               |
| `ln -s target link`                       | `ansible.builtin.file` with `state: link`, `src:` and `path:` |                                               |
| `chmod`, `chown`, `chgrp`                 | `mode`, `owner`, `group` on file/copy/template                | Don't run as separate tasks                   |
| `apt-get install pkg`                     | `ansible.builtin.apt` (or `package`)                          | `update_cache: yes` for `apt update`          |
| `yum install pkg` / `dnf install pkg`     | `ansible.builtin.yum` / `ansible.builtin.dnf` (or `package`)  |                                               |
| `pip install pkg`                         | `ansible.builtin.pip`                                         | Set `executable:` for specific pip            |
| `useradd`, `usermod`                      | `ansible.builtin.user`                                        | Handles home dir, shell, groups, password     |
| `groupadd`                                | `ansible.builtin.group`                                       |                                               |
| `systemctl start service`                 | `ansible.builtin.service` with `state: started`               |                                               |
| `systemctl enable service`                | `ansible.builtin.service` with `enabled: yes`                 |                                               |
| `systemctl restart service`               | `ansible.builtin.service` with `state: restarted`             | Better: notify a handler                      |
| `curl -O url` / `wget url`                | `ansible.builtin.get_url`                                     | Set `checksum:` for verification              |
| `tar -xzf archive.tar.gz`                 | `ansible.builtin.unarchive`                                   | `remote_src: yes` if archive is on the target |
| `echo "line" >> file`                     | `ansible.builtin.lineinfile`                                  | Ensures the line exists exactly once          |
| `cat > file <<EOF...EOF`                  | `ansible.builtin.copy` with `content:`                        | Or `template` if vars are involved            |
| `sed -i 's/old/new/' file`                | `ansible.builtin.lineinfile` or `replace`                     | `replace` for arbitrary regex substitution    |
| `crontab -e` (add a job)                  | `ansible.builtin.cron`                                        | Idempotent — handles duplicates by name       |
| `mount /dev/X /mnt/Y` (+ fstab)           | `ansible.posix.mount`                                         | Handles both the mount and fstab              |

## Control flow

### Conditionals

Shell:

```bash
if [ -f /etc/debian_version ]; then
    apt-get install nginx
fi
```

Ansible:

```yaml
- name: Install nginx on Debian
  ansible.builtin.apt:
    name: nginx
  when: ansible_facts['os_family'] == "Debian"
```

Notice how the test became fact-based. The shell version probes the filesystem; the Ansible version uses the fact Ansible already gathered. More portable, faster, more idiomatic.

Shell:

```bash
if [ ! -f /opt/app/.installed ]; then
    /opt/app/install.sh
fi
```

Ansible (when you must use shell):

```yaml
- name: Run installer
  ansible.builtin.shell: /opt/app/install.sh
  args:
    creates: /opt/app/.installed # skip if this file exists
```

`creates:` is the same idea as the shell guard, but Ansible-native.

### Loops

Shell:

```bash
for user in alice bob carol; do
    useradd "$user"
done
```

Ansible:

```yaml
- name: Create users
  ansible.builtin.user:
    name: "{{ item }}"
    state: present
  loop:
    - alice
    - bob
    - carol
```

For more structured data:

```yaml
- name: Create users with attributes
  ansible.builtin.user:
    name: "{{ item.name }}"
    uid: "{{ item.uid }}"
    groups: "{{ item.groups }}"
  loop:
    - { name: alice, uid: 1001, groups: [wheel, docker] }
    - { name: bob, uid: 1002, groups: [developers] }
```

### Functions

Shell functions don't have a direct equivalent — the right pattern is usually to extract the function's behavior into a separate task file and use `import_tasks:` or `include_tasks:`:

```yaml
# In the main playbook
- name: Set up an environment
  ansible.builtin.include_tasks: setup_env.yml
  vars:
    env_name: production

# In setup_env.yml
- name: Create env directory
  ansible.builtin.file:
    path: "/opt/{{ env_name }}"
    state: directory

- name: Drop env config
  ansible.builtin.template:
    src: env.conf.j2
    dest: "/opt/{{ env_name }}/config"
```

Or, when the "function" is genuinely reusable across projects, make it a role.

## When `shell`/`command` is the right answer

Some operations genuinely don't have an idempotent module equivalent. In that case:

- Prefer `ansible.builtin.command` over `ansible.builtin.shell` — `command` doesn't go through a shell, so it can't accidentally expand glob patterns or run pipelines you didn't intend. Use `shell` only when you actually need shell semantics (pipes, redirects, variable expansion, `&&`/`||`).
- Always add an idempotency guard. The patterns:

  ```yaml
  # Run only if this file doesn't exist
  args:
    creates: /opt/app/.installed

  # Run only if this file does exist
  args:
    removes: /opt/app/lock

  # Run always, but only report "changed" under specific output
  changed_when: "'Updated' in result.stdout"

  # Combined: a script that prints "Already done" or actually does the work
  register: result
  changed_when: "'No change' not in result.stdout"
  ```

- Set `failed_when:` when the default "nonzero is failure" rule is wrong:
  ```yaml
  - name: Check if pattern exists
    ansible.builtin.shell: "grep -q 'pattern' /etc/config"
    register: grep_result
    failed_when: grep_result.rc not in [0, 1] # 0=found, 1=not found, both OK
    changed_when: false
  ```

## Extracting variables

A script full of hardcoded values like:

```bash
APP_VERSION="2.1.0"
INSTALL_DIR="/opt/myapp"
SERVICE_USER="appuser"
SERVICE_PORT=8080
```

becomes, in Ansible, a role with these in `defaults/main.yml`:

```yaml
# roles/myapp/defaults/main.yml
app_version: "2.1.0"
install_dir: /opt/myapp
service_user: appuser
service_port: 8080
```

Then the tasks reference `{{ app_version }}`, `{{ install_dir }}`, etc. Now a caller can deploy a different version without forking the role: `vars: { app_version: "2.2.0" }`.

## Worked example

A shell script:

```bash
#!/bin/bash
set -e

# Install nginx
apt-get update
apt-get install -y nginx

# Write config
cat > /etc/nginx/sites-available/myapp <<EOF
server {
    listen 80;
    server_name $1;
    root /var/www/myapp;
}
EOF

# Enable site
ln -sf /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/myapp

# Restart nginx
systemctl restart nginx
systemctl enable nginx
```

The Ansible conversion:

```yaml
---
- name: Configure myapp web server
  hosts: webservers
  become: true

  vars:
    app_server_name: "{{ server_name | default('localhost') }}"

  tasks:
    - name: Install nginx
      ansible.builtin.apt:
        name: nginx
        state: present
        update_cache: yes
        cache_valid_time: 3600 # don't re-update if already updated in last hour

    - name: Deploy site config
      ansible.builtin.template:
        src: myapp.conf.j2
        dest: /etc/nginx/sites-available/myapp
        mode: "0644"
      notify: reload nginx

    - name: Enable site
      ansible.builtin.file:
        src: /etc/nginx/sites-available/myapp
        dest: /etc/nginx/sites-enabled/myapp
        state: link
      notify: reload nginx

    - name: Ensure nginx is running and enabled
      ansible.builtin.service:
        name: nginx
        state: started
        enabled: yes

  handlers:
    - name: reload nginx
      ansible.builtin.service:
        name: nginx
        state: reloaded
```

With `templates/myapp.conf.j2`:

```nginx
server {
    listen 80;
    server_name {{ app_server_name }};
    root /var/www/myapp;
}
```

Differences worth noting:

- The shell `apt-get install -y` runs every time. The Ansible `apt:` only runs if nginx isn't already installed.
- The shell `cat >` rewrites the file every run. The Ansible `template:` rewrites only when the rendered content differs.
- The shell `systemctl restart` restarts unconditionally. The Ansible `notify: reload nginx` reloads only if config changed, and reload preserves connections where restart drops them.
- `cache_valid_time: 3600` means `apt update` only runs if the cache is older than an hour — much faster than running on every play.
- The server name is now a variable; the original was a positional argument. Either is fine; the Ansible version is more self-documenting.

This is the model. Every shell-to-Ansible conversion follows the same pattern: identify the desired end state, find the module that converges to it, parameterize the values that should be configurable, hand restart/reload off to a handler.

## A workflow that works

1.  Read the entire script before writing anything. Identify the major phases.
2.  List each operation. For each, name the module that achieves the same end state.
3.  Identify the values worth parameterizing — versions, paths, usernames, ports.
4.  Write tasks in the order dependencies require — directories before files in them, packages before the services they enable.
5.  Convert restart/reload calls to handlers.
6.  Run `--syntax-check`, then `--check --diff`, then for real, then again. The "again" is the only thing that catches non-idempotent tasks.

## Windows: PowerShell-to-Ansible mapping

The same workflow applies to PowerShell scripts: read the whole thing, identify the desired end state per step, pick the module that converges to it, parameterize. For Windows targets the module namespaces are `ansible.windows.*`, `community.windows.*`, and `chocolatey.chocolatey.*` — see `windows-modules.md` for the full picker.

Linux module → Windows module equivalent:

| Linux (ansible.builtin)   | Windows equivalent                                                                                                 |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `apt` / `dnf` / `package` | `chocolatey.chocolatey.win_chocolatey` (or `ansible.windows.win_package` for MSI/EXE)                              |
| `service`                 | `ansible.windows.win_service`                                                                                      |
| `user`                    | `ansible.windows.win_user`                                                                                         |
| `group`                   | `ansible.windows.win_group` (+ `community.windows.win_group_membership` for members)                               |
| `file`                    | `ansible.windows.win_file`                                                                                         |
| `copy`                    | `ansible.windows.win_copy`                                                                                         |
| `template`                | `ansible.windows.win_template`                                                                                     |
| `lineinfile`              | `community.windows.win_lineinfile`                                                                                 |
| `command` / `shell`       | `ansible.windows.win_command` / `ansible.windows.win_shell`                                                        |
| `reboot`                  | `ansible.windows.win_reboot`                                                                                       |
| `wait_for`                | `ansible.windows.win_wait_for` (on-host) / `ansible.builtin.wait_for` + `delegate_to: localhost` (from controller) |
| `cron`                    | `community.windows.win_scheduled_task`                                                                             |
| `setup`                   | `ansible.windows.setup`                                                                                            |
| `uri`                     | `ansible.windows.win_uri`                                                                                          |
| `firewalld` / `ufw`       | `community.windows.win_firewall_rule`                                                                              |
| `timezone`                | `community.windows.win_timezone`                                                                                   |
| `archive` / `unarchive`   | `community.windows.win_unzip` (+ `community.windows.win_zip` for create)                                           |
| `acl`                     | `ansible.windows.win_acl` (+ `community.windows.win_acl_inheritance`)                                              |

PowerShell-construct → Ansible-module quick reference:

| PowerShell                                       | Ansible                                                       |
| ------------------------------------------------ | ------------------------------------------------------------- |
| `Install-WindowsFeature` / `Add-WindowsFeature`  | `ansible.windows.win_feature`                                 |
| `Enable-WindowsOptionalFeature`                  | `ansible.windows.win_optional_feature`                        |
| `Set-Service` / `Start-Service` / `Stop-Service` | `ansible.windows.win_service`                                 |
| `New-LocalUser` / `Set-LocalUser`                | `ansible.windows.win_user`                                    |
| `Add-LocalGroupMember`                           | `community.windows.win_group_membership`                      |
| `Set-ItemProperty` / `New-Item` on `HKLM:\...`   | `ansible.windows.win_regedit`                                 |
| `[Environment]::SetEnvironmentVariable(...)`     | `community.windows.win_environment`                           |
| `Install-Module` (PSGallery)                     | `community.windows.win_psmodule`                              |
| `choco install`                                  | `chocolatey.chocolatey.win_chocolatey`                        |
| `Set-TimeZone`                                   | `community.windows.win_timezone`                              |
| `Restart-Computer` + `Wait-Service WinRM`        | `ansible.windows.win_reboot`                                  |
| `Invoke-WebRequest` (idempotency-aware)          | `ansible.windows.win_uri` (`get_url` analogue: `win_get_url`) |
| `Invoke-DscResource`                             | `ansible.windows.win_dsc`                                     |

Conversion gotchas specific to PowerShell:

- **Don't translate line-by-line.** A `.ps1` of "install IIS, configure site, restart" becomes three Ansible tasks (`win_feature`, `win_template` + handler, `win_service`), not three `win_shell` blocks.
- **`Set-Content` / `Out-File` → `win_template` or `win_copy`**, not `win_shell` echo redirects. Templates are check-mode-safe and report changed only when content differs.
- **`if (Test-Path) { ... }` guards → use the module's natural idempotency** instead of replicating the guard in `win_shell`. `win_file: state: directory` already no-ops if the directory exists.
- **`try { ... } catch { ... }` for error handling → use `failed_when:` / `block:`/`rescue:`** at the Ansible level, not inside a `win_shell` block. Errors should be visible in the play recap, not swallowed.
- **`Write-Host` output is invisible** to Ansible unless you `register:`. Use `Write-Output` (or just emit values) in any script you intend to capture output from. Pattern details in `windows.md` "Capturing & parsing output".
