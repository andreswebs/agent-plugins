# Error handling

By default, Ansible stops a play on the first task that fails on a given host. That host is removed from the host list for subsequent tasks in the play. Other hosts keep going (unless you set `any_errors_fatal: yes`).

When the default isn't right — because a task is expected to sometimes fail, or "failure" means something different than nonzero exit, or you need a cleanup step regardless — Ansible has four mechanisms: `ignore_errors`, `failed_when`, `changed_when`, and `block`/`rescue`/`always`.

## ignore_errors — keep going through a known-flaky task

```yaml
- name: Remove an optional file
  ansible.builtin.file:
    path: /tmp/maybe_exists
    state: absent
  ignore_errors: true
```

`ignore_errors: true` lets a task fail without stopping the play. The task still reports `failed: true` in the registered result, so you can check and react.

This is the right tool when:

- A task might fail because of preconditions you don't control (file that may or may not exist, optional service that may or may not be running).
- You want to log the failure and continue rather than stop the play.

It is the **wrong** tool when:

- You want "failure" to mean something different than nonzero exit. That's `failed_when:`.
- You want to suppress noisy `changed` output. That's `changed_when: false`.
- The task should never actually fail. Fix the task instead of muting it.

## failed_when — define what failure means for this task

`shell` and `command` tasks fail on any nonzero return code by default. Sometimes that's wrong:

```yaml
- name: Check if pattern is in file
  ansible.builtin.shell: "grep -q 'pattern' /etc/myfile"
  register: grep_result
  failed_when: grep_result.rc > 1 # rc=0 found, rc=1 not found, rc>1 actual error
  changed_when: false
```

`grep` exits 0 if found, 1 if not found, 2+ if there's a real error. Without `failed_when:`, "not found" would crash the play.

`failed_when:` accepts an expression (or list of expressions, implicit AND):

```yaml
- name: Multi-condition failure
  ansible.builtin.shell: "some_command"
  register: result
  failed_when:
    - result.rc != 0
    - "'expected_error' not in result.stderr"
  # Fails only if both: nonzero exit AND stderr does not contain "expected_error"
```

To **never** fail on this task no matter what:

```yaml
failed_when: false
```

(Use sparingly — usually `ignore_errors: true` is the more honest signal.)

## changed_when — control the "changed" report

`shell` and `command` always report `changed: true` because Ansible can't tell whether the command modified anything. Override this:

```yaml
- name: Read-only check, never a change
  ansible.builtin.shell: "df -h /var"
  register: disk
  changed_when: false

- name: Run a script that prints "Updated" or "No change"
  ansible.builtin.shell: "/usr/local/bin/sync_config.sh"
  register: sync_result
  changed_when: "'Updated' in sync_result.stdout"
  failed_when: "'Error' in sync_result.stderr"
```

`changed_when: false` is essential on read-only `shell`/`command` tasks — otherwise the playbook can never pass the second-run idempotency check.

## block / rescue / always — try / catch / finally

For grouped error handling, especially when failure should trigger recovery and cleanup must always run:

```yaml
- name: Database migration with safety net
  block:
    - name: Take backup
      ansible.builtin.shell: "pg_dump mydb > /backup/pre_migration.sql"
      changed_when: true

    - name: Run migration
      ansible.builtin.shell: "/opt/app/migrate.sh"
      register: migration
      failed_when: "'ERROR' in migration.stderr"

    - name: Verify integrity
      ansible.builtin.shell: "/opt/app/verify_db.sh"

  rescue:
    - name: Restore from backup
      ansible.builtin.shell: "psql mydb < /backup/pre_migration.sql"

    - name: Alert
      ansible.builtin.debug:
        msg: "Migration failed and was rolled back"

  always:
    - name: Record the migration attempt
      ansible.builtin.lineinfile:
        path: /var/log/migrations.log
        line: "{{ ansible_date_time.iso8601 }}: attempted migration"
        create: yes
```

Semantics:

- `block:` runs in order. If any task fails, remaining tasks in the block are skipped and `rescue:` runs.
- `rescue:` runs only if a task in `block:` failed. It can itself fail, in which case the whole structure fails.
- `always:` runs no matter what — block success, block failure, or rescue failure. Used for cleanup, logging, releasing locks.

Within `rescue:`, the variable `ansible_failed_task` gives the failing task, and `ansible_failed_result` gives its result. Useful for conditional recovery:

```yaml
rescue:
  - name: Handle specific error
    ansible.builtin.debug:
      msg: "Task '{{ ansible_failed_task.name }}' failed: {{ ansible_failed_result.msg }}"
```

## Strategies for whole-play failure handling

| You want                                        | Set this                                                                     |
| ----------------------------------------------- | ---------------------------------------------------------------------------- |
| One host's failure shouldn't stop others        | Default behavior; do nothing                                                 |
| If any host fails, abort entire play            | `any_errors_fatal: yes` on the play                                          |
| Tolerate up to N% host failures before aborting | `max_fail_percentage: 25` on the play                                        |
| Run pending handlers even when later tasks fail | `force_handlers: yes` on the play, or `--force-handlers` on the command line |
| Stop on warning messages too                    | `error_on_undefined_vars: true` and similar in `ansible.cfg`                 |

## Common patterns

### Optional setup task

```yaml
- name: Try to set up something nice-to-have
  ansible.builtin.package:
    name: optional-tool
    state: present
  ignore_errors: true
  register: optional_install

- name: Note if it failed
  ansible.builtin.debug:
    msg: "optional-tool not available, continuing without it"
  when: optional_install is failed
```

### Validating before committing

```yaml
- name: Deploy config file (validated)
  ansible.builtin.template:
    src: app.conf.j2
    dest: /etc/app/app.conf
    validate: "/usr/local/bin/app --check-config %s"
```

`validate:` runs the command with `%s` replaced by the temp file. If it fails, the file is never moved into place. Built into `template`, `copy`, `lineinfile`, `blockinfile`.

### Retrying flaky operations

```yaml
- name: Wait for app to respond
  ansible.builtin.uri:
    url: "http://localhost:8080/health"
    status_code: 200
  retries: 10
  delay: 5
  register: result
  until: result.status == 200
```

`until:` is the success condition; `retries:`/`delay:` control how often and how many times. The task only fails after exhausting all retries.

## What not to do

- **Don't put `ignore_errors: true` on every shell task** to suppress noise. If a task fails routinely, it should either use `failed_when:` to redefine failure, or be wrapped in `block`/`rescue`.
- **Don't catch and swallow.** If `rescue:` doesn't do anything except log, the play continues as if nothing was wrong. That's only correct if "logged and continued" is the actual desired behavior.
- **Don't combine `ignore_errors` with `failed_when`** unless you know exactly what each is doing. They interact in non-obvious ways. Prefer one or the other.
