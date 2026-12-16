# Modules

Picking the right module is the single most common source of "but it works in my shell" problems. Ansible modules are designed to converge state, not run commands. When you want to "run `apt-get install nginx`," the module isn't `shell`, it's `ansible.builtin.apt`.

## Use FQCN — always

Write the fully-qualified name: `ansible.builtin.copy`, not `copy`. Short names resolve to the builtin only when no collection has shadowed them, which makes the short form a hidden dependency on what's installed. FQCN is unambiguous, costs nothing, and matches what `ansible-doc` shows.

The three namespaces you'll see most:

- `ansible.builtin.*` — bundled with Ansible itself. `copy`, `file`, `template`, `package`, `service`, `user`, `lineinfile`, `shell`, `command`, `debug`, `set_fact`, `assert`, `stat`, `wait_for`, `uri`, `get_url`, `unarchive`, `cron`, `mount`, `systemd`.
- `ansible.posix.*` — POSIX-system extensions. `synchronize` (rsync), `firewalld`, `selinux`, `sysctl`, `mount` variants. Needs `ansible-galaxy collection install ansible.posix`.
- `community.general.*` — large grab-bag collection. `archive`, `htpasswd`, `nginx_status_info`, hundreds of others. Needs `ansible-galaxy collection install community.general`.

For **Windows targets**, the module namespaces are entirely different (`ansible.windows.*`, `community.windows.*`, `chocolatey.chocolatey.*`) and the patterns differ enough that they live in a dedicated reference. See `windows-modules.md` for the Windows module picker and `windows.md` for connection setup and PowerShell patterns.

## Module selection by task

| You want to                      | Use                                            | Notes                                                                                                                                                         |
| -------------------------------- | ---------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Make sure a package is installed | `ansible.builtin.package`                      | OS-agnostic; falls back to apt/yum/dnf/pacman. Use `ansible.builtin.apt` or `ansible.builtin.yum` only when you need OS-specific options like `update_cache:` |
| Manage a service                 | `ansible.builtin.service`                      | Cross-init; use `ansible.builtin.systemd` for systemd-specific features (`daemon_reload:`, `masked:`)                                                         |
| Write a static file              | `ansible.builtin.copy`                         | Use `content:` for inline strings, `src:` for files                                                                                                           |
| Write a file from a template     | `ansible.builtin.template`                     | Source ends in `.j2`. Variables and Jinja2 expressions render at task time                                                                                    |
| Ensure a directory exists        | `ansible.builtin.file` with `state: directory` | Same module handles files, symlinks, hard links, and absence                                                                                                  |
| Make sure a line is in a file    | `ansible.builtin.lineinfile`                   | For single lines. For structured config, prefer `template` over many `lineinfile` calls                                                                       |
| Block of lines (marker-fenced)   | `ansible.builtin.blockinfile`                  | Ansible inserts BEGIN/END markers and rewrites between them                                                                                                   |
| Download a file                  | `ansible.builtin.get_url`                      | Set `checksum:` for verification, `creates:` for idempotency                                                                                                  |
| Extract an archive               | `ansible.builtin.unarchive`                    | `remote_src: yes` if the archive is already on the target                                                                                                     |
| Create/update a user             | `ansible.builtin.user`                         | Handles home dir, shell, groups, password hash, ssh key via `authorized_key` module                                                                           |
| Add an SSH key                   | `ansible.posix.authorized_key`                 | Idempotent, supports key options                                                                                                                              |
| Run an arbitrary command         | `ansible.builtin.command`                      | No shell features (no pipes, redirects, variable expansion). Safer than `shell` when you don't need shell semantics                                           |
| Run an arbitrary shell pipeline  | `ansible.builtin.shell`                        | Last resort; needs `creates:`, `removes:`, or `changed_when:` to be idempotent                                                                                |
| Print a value                    | `ansible.builtin.debug`                        | `msg:` for strings, `var:` for variables                                                                                                                      |
| Set a variable mid-play          | `ansible.builtin.set_fact`                     | Higher precedence than most other variable sources                                                                                                            |
| Wait for a port or condition     | `ansible.builtin.wait_for`                     | Use after starting a service before talking to it                                                                                                             |
| Make an HTTP request             | `ansible.builtin.uri`                          | Health checks, API interactions                                                                                                                               |

## Idempotency invariants per module

Most modules are idempotent automatically. These are the ones that need help:

- **`shell` / `command`**: Always report `changed: true` unless you tell them when "no change" means. Use one of:
  - `creates: /path/to/marker` — skip if path exists
  - `removes: /path/to/marker` — skip if path doesn't exist
  - `changed_when: "'updated' in result.stdout"` — change only if output indicates it
- **`uri`**: Always reports `changed: true` for non-GET methods unless you set `changed_when:`.
- **`get_url`**: Idempotent only if `checksum:` is set or the target file's mtime matches. Without these it may re-download every run.

## Module choice gotchas

- `copy` vs `template`: if any part of the content depends on a variable, use `template`. `copy` with `content:` works but loses the `.j2` convention that signals "this has variables in it."
- `apt` vs `package`: cross-platform playbooks should use `package`; OS-specific playbooks can use `apt`/`yum`/`dnf` for module-specific features like `update_cache: yes` (apt) or `enablerepo:` (yum).
- `service` vs `systemd`: `service` is fine for `started`/`stopped`/`restarted`/`enabled`. Switch to `systemd` when you need `daemon_reload:` (after writing a unit file), `masked:`, or scope control.
- `file` for directories: `state: directory` does _not_ create parent directories by default. If you need parents, the module handles it correctly only when each parent is also managed — or use `recurse: yes` for ownership/permission propagation.
- `apt_repository` vs `deb822_repository`: `apt_repository` is deprecated for removal in ansible-core 2.25. `deb822_repository` writes the modern `.sources` file under `/etc/apt/sources.list.d/<name>.sources` and accepts `signed_by:` for a keyring path. Two quirks worth knowing before you switch:
  - **It requires `python3-debian` on the target.** The error is `python3-debian is not installed, and install_python_debian is False`. Either pre-install the package or pass `install_python_debian: true` to let the module apt-install it.
  - **It does not refresh the apt cache when the repo changes.** `apt_repository` did this implicitly; `deb822_repository` does not. Register the result and run an explicit `apt: update_cache=true` gated on `<result>.changed`, or notify a handler that does the same.

## Looking up a module you don't know

```bash
ansible-doc ansible.builtin.copy            # full docs
ansible-doc -s ansible.builtin.copy         # short form (just params)
ansible-doc -l | grep -i firewall           # search by name
```

This is faster and more reliable than guessing — `ansible-doc` reflects the version actually installed, including any quirks in option names.

## A reasonable template playbook

```yaml
---
- name: Configure web tier
  hosts: webservers
  become: true

  tasks:
    - name: Ensure nginx is installed
      ansible.builtin.package:
        name: nginx
        state: present

    - name: Deploy nginx config
      ansible.builtin.template:
        src: nginx.conf.j2
        dest: /etc/nginx/nginx.conf
        mode: "0644"
        validate: "nginx -t -c %s"
      notify: reload nginx

    - name: Ensure nginx is running
      ansible.builtin.service:
        name: nginx
        state: started
        enabled: true

  handlers:
    - name: reload nginx
      ansible.builtin.service:
        name: nginx
        state: reloaded
```

Two details worth pointing out: `validate:` runs a syntax check on the rendered template before the file is moved into place — if `nginx -t` fails, the existing file is untouched. `notify:` plus a handler means the reload happens once at end of play, only if the template actually changed.
