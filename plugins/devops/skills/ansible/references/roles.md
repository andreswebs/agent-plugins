# Roles

A role is a reusable bundle of tasks, variables, files, templates, and handlers, organized in a directory layout Ansible knows how to load. Roles are the right unit of automation when you find yourself wanting to reuse the same set of tasks across plays or projects, or when a single playbook is growing past ~100 lines of tasks.

When _not_ to use a role: a one-off playbook, or a sequence so short it doesn't warrant the directory overhead. Premature roles are a common drag — they add navigation cost without saving any work.

## Directory layout

The full structure (created by `ansible-galaxy role init <name>`):

```
roles/
└── my-role/
    ├── defaults/
    │   └── main.yml        # default variables (lowest precedence — meant to be overridden)
    ├── vars/
    │   └── main.yml        # role variables (higher precedence — internal constants)
    ├── tasks/
    │   └── main.yml        # main task list
    ├── handlers/
    │   └── main.yml        # handlers, named for notify:
    ├── files/              # static files for copy:
    ├── templates/          # .j2 templates for template:
    ├── meta/
    │   └── main.yml        # metadata, dependencies
    └── README.md           # human-readable docs
```

You don't need every directory — only `tasks/main.yml` is strictly required. Add the others when you need them.

A minimal role:

```
roles/
└── nginx/
    ├── defaults/main.yml
    ├── tasks/main.yml
    ├── handlers/main.yml
    └── templates/nginx.conf.j2
```

## What goes where

| Directory           | Contents                                                                  | Loaded automatically? |
| ------------------- | ------------------------------------------------------------------------- | --------------------- |
| `defaults/main.yml` | Default values for variables that callers might override                  | Yes                   |
| `vars/main.yml`     | Role-internal constants the caller shouldn't touch                        | Yes                   |
| `tasks/main.yml`    | The role's main task list                                                 | Yes                   |
| `handlers/main.yml` | Handlers the tasks notify                                                 | Yes                   |
| `files/`            | Static files referenced by `copy:` (no `src:` path needed, just filename) | Referenced by name    |
| `templates/`        | Jinja2 templates referenced by `template:` (same convention)              | Referenced by name    |
| `meta/main.yml`     | Role metadata, dependencies on other roles                                | Yes                   |

Inside `tasks/main.yml` you can reference template/file resources by bare name:

```yaml
- name: Write nginx config
  ansible.builtin.template:
    src: nginx.conf.j2 # resolves to roles/nginx/templates/nginx.conf.j2
    dest: /etc/nginx/nginx.conf

- name: Copy static file
  ansible.builtin.copy:
    src: error.html # resolves to roles/nginx/files/error.html
    dest: /usr/share/nginx/html/error.html
```

## defaults/ vs vars/

This split exists for one purpose: tell the caller what's safe to override.

- `defaults/main.yml` — "here are reasonable defaults; override anything you want." Sits at the **lowest** precedence rank, so anything else takes priority.
- `vars/main.yml` — "these are role internals; please don't touch." Sits high in precedence, so it's hard (not impossible) to override.

```yaml
# roles/nginx/defaults/main.yml
nginx_port: 80
nginx_worker_processes: auto
nginx_user: www-data
ssl_enabled: false

# roles/nginx/vars/main.yml
nginx_config_path: /etc/nginx/nginx.conf
nginx_required_packages:
  - nginx
  - openssl
```

A caller can pass `nginx_port: 8080` to change the port. Overriding `nginx_config_path` requires the caller to do something more deliberate.

## Using a role

Three syntaxes, slightly different semantics.

### `roles:` block (most common)

```yaml
- hosts: webservers
  roles:
    - common
    - nginx
    - role: app
      vars:
        app_port: 8080
```

Roles in the `roles:` block run **before** the play's `tasks:`. Pre-play if you want them after, use `pre_tasks`/`post_tasks`:

```yaml
- hosts: webservers
  pre_tasks:
    - name: System update
      ansible.builtin.apt: update_cache=yes
  roles:
    - nginx
  tasks:
    - name: Custom verification
      ansible.builtin.uri:
        url: http://localhost
```

### `import_role` — static include in a task list

```yaml
- hosts: webservers
  tasks:
    - name: Install nginx role
      ansible.builtin.import_role:
        name: nginx

    - name: Custom step after nginx
      ansible.builtin.debug:
        msg: "nginx is up"
```

`import_role` is processed at parse time — conditionals and loops apply to _each task in the role_ individually.

### `include_role` — dynamic include at runtime

```yaml
- hosts: all
  tasks:
    - name: Include the right role per OS
      ansible.builtin.include_role:
        name: "setup_{{ ansible_facts['os_family'] | lower }}"
```

`include_role` is processed at runtime. Conditionals apply to the include statement itself, not to each task. You can loop over `include_role`; you can't loop over `import_role` or `roles:`.

| Behavior               | `roles:`                | `import_role`     | `include_role`             |
| ---------------------- | ----------------------- | ----------------- | -------------------------- |
| When parsed            | Parse time              | Parse time        | Runtime                    |
| When can it be used    | Before play tasks       | In tasks:         | In tasks:                  |
| Loop support           | No                      | No                | Yes                        |
| Conditional applies to | Each task in role       | Each task in role | The include itself         |
| Tags inheritance       | Tasks inherit role tags | Tasks inherit     | Only the include is tagged |
| Most common choice     | Yes                     | Sometimes         | When you need dynamic      |

Default to `roles:` for static composition, `include_role` for dynamic selection, `import_role` when you specifically need a role's tasks inserted into the current task list.

## Role dependencies

`meta/main.yml` can declare roles that must run before this one:

```yaml
# roles/app/meta/main.yml
---
dependencies:
  - role: common
  - role: nginx
    vars:
      nginx_port: 8080
  - role: postgresql
    when: use_database | default(true)
```

When `app` runs, Ansible first runs `common`, then `nginx` (with `nginx_port=8080`), then `postgresql` (if `use_database` is truthy), then `app`'s own tasks. By default a dependency role only runs once per play — set `allow_duplicates: true` in the dependency's own `meta/main.yml` if you genuinely need it to run multiple times.

## What makes a good role

- **Single responsibility.** "Install and configure nginx" is one role. "Install nginx and set up PHP and configure MySQL" is three roles.
- **Idempotent.** Running the role twice produces no changes the second time. Test this.
- **Documented.** A `README.md` that lists the variables the role consumes (with their defaults) is the single highest-leverage piece of role documentation.
- **Reasonable defaults.** Defaults should produce a working system without any overrides for the simple case.
- **No assumptions about caller layout.** The role shouldn't reach into the caller's `group_vars/`. If it needs a value, declare a default and let the caller override.

A README pattern that works:

```markdown
# Role: nginx

Installs and configures nginx as a web server.

## Variables

| Variable          | Default  | Description                |
| ----------------- | -------- | -------------------------- |
| nginx_port        | 80       | Port nginx listens on      |
| nginx_ssl_enabled | false    | Enable SSL listener on 443 |
| nginx_user        | www-data | Unix user nginx runs as    |

## Example

    - hosts: webservers
      roles:
        - role: nginx
          vars:
            nginx_port: 8080
            nginx_ssl_enabled: true
```

## Tags inside roles

Tag every task that should be runnable selectively. Use tags consistently across roles:

```yaml
- name: Install nginx
  ansible.builtin.package:
    name: nginx
  tags: [install, packages]

- name: Deploy config
  ansible.builtin.template:
    src: nginx.conf.j2
    dest: /etc/nginx/nginx.conf
  tags: [config]
```

Then on the command line: `ansible-playbook site.yml --tags config` runs only the config tasks across all roles. Special tags:

- `always` — runs regardless of `--tags` / `--skip-tags`.
- `never` — runs only when explicitly requested by tag.

## Common role mistakes

- **Putting everything in `vars/`** so callers can't override anything. Use `defaults/` unless the value is truly internal.
- **Forgetting handlers exist.** A role that uses `shell: systemctl restart nginx` instead of `notify: restart nginx` will restart on every run.
- **Hardcoding paths and versions.** Extract to `defaults/main.yml` so callers can override per-environment.
- **One role doing too much.** If a role's tasks are split into clear phases that callers might want independently, those are probably separate roles or at least tag-separated sections.
