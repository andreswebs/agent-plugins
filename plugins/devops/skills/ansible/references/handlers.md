# Handlers

Handlers are tasks that run only when notified, and only once per play regardless of how many notifications they receive. They exist so config-change tasks can trigger a service reload exactly once at the end, instead of restarting after every individual change.

## The notify/handler pattern

``` yaml
- hosts: webservers
  tasks:
    - name: Update nginx config
      ansible.builtin.template:
        src: nginx.conf.j2
        dest: /etc/nginx/nginx.conf
      notify: reload nginx

    - name: Update SSL cert
      ansible.builtin.copy:
        src: ssl.crt
        dest: /etc/nginx/ssl.crt
      notify: reload nginx

    - name: Update SSL key
      ansible.builtin.copy:
        src: ssl.key
        dest: /etc/nginx/ssl.key
        mode: "0600"
      notify: reload nginx

  handlers:
    - name: reload nginx
      ansible.builtin.service:
        name: nginx
        state: reloaded
```

Even if all three template/copy tasks change, `reload nginx` runs exactly once. If none of them changed, the handler doesn't run at all.

## The rules that catch people out

- **Handlers run at end of play, not after the notifying task.** If the playbook fails between the notification and end-of-play, the handler never runs. Use `meta: flush_handlers` to force handlers to run mid-play when later tasks depend on the reload having happened.
- **Handlers run once, no matter how many times notified.** This is the point of handlers — it's not a bug.
- **Handlers run in the order they're defined**, not the order they were notified. If you notify `restart_b` then `restart_a`, but `restart_a` is defined before `restart_b`, `restart_a` runs first.
- **Handler names must match exactly.** `notify: reload nginx` won't fire `Reload Nginx`. Case and whitespace matter.
- **A task that's not `changed` doesn't notify.** This is also the point — handlers only fire when something actually changed.
- **By default, a failed task earlier in the play skips handlers.** Pass `--force-handlers` on the command line, or set `force_handlers: yes` in the play, to run pending handlers even if a later task fails.

## flush_handlers — running handlers mid-play

When a later task needs the service to have been restarted before it runs:

``` yaml
- name: Update systemd unit file
  ansible.builtin.copy:
    src: myapp.service
    dest: /etc/systemd/system/myapp.service
  notify: daemon-reload

- name: Force handlers to run now
  ansible.builtin.meta: flush_handlers

- name: Start the service (needs the new unit file loaded)
  ansible.builtin.service:
    name: myapp
    state: started
```

Without `flush_handlers`, the `service: started` task would run with the old unit file still loaded — likely producing a confusing failure.

## Multiple handlers from one notification

`notify:` can take a list:

``` yaml
- name: Deploy new app version
  ansible.builtin.copy:
    src: app.jar
    dest: /opt/app/app.jar
  notify:
    - stop service
    - clear cache
    - start service

handlers:
  - name: stop service
    ansible.builtin.service:
      name: myapp
      state: stopped

  - name: clear cache
    ansible.builtin.file:
      path: /var/cache/myapp
      state: absent

  - name: start service
    ansible.builtin.service:
      name: myapp
      state: started
```

Handlers run in definition order: stop → clear → start. The deploy task's notification fires all three.

## listen — many handlers, one event

Useful when several handlers share a trigger, especially across roles where the notifying task doesn't know all the handler names:

``` yaml
- name: Update web config
  ansible.builtin.template:
    src: web.conf.j2
    dest: /etc/web.conf
  notify: web configuration changed

handlers:
  - name: reload nginx
    ansible.builtin.service:
      name: nginx
      state: reloaded
    listen: web configuration changed

  - name: bump varnish cache version
    ansible.builtin.command: varnishadm ban "obj.http.x-cache-version != {{ ansible_date_time.epoch }}"
    listen: web configuration changed

  - name: notify monitoring
    ansible.builtin.uri:
      url: "https://monitor.example.com/config-updated"
      method: POST
    listen: web configuration changed
```

The task says `notify: web configuration changed` and all three handlers fire because they listen to that event. Adding a fourth handler later means editing only the handlers list — the task stays the same.

## When not to use handlers

Handlers are for "something changed, react to it." They're the wrong tool when:

- The action needs to happen on every run, regardless of whether anything changed. Make it a regular task with appropriate idempotency.
- The action is part of the work itself, not a reaction to it. E.g., "install package, then start it" — start is part of the work, not a notification.
- You need ordering between handler-like steps and regular tasks. Use `flush_handlers`, or convert the handlers to regular tasks with explicit `when:` conditions on registered results.

## Handler patterns by service

| Service action                                       | Idiomatic handler                               |
| ---------------------------------------------------- | ----------------------------------------------- |
| Reload (pick up config without dropping connections) | `service: name=X state=reloaded`                |
| Restart (full stop/start)                            | `service: name=X state=restarted`               |
| Reload systemd unit definitions                      | `systemd: daemon_reload: yes`                   |
| Reload sysctl                                        | `command: sysctl -p` with `changed_when: false` |
| Clear app cache                                      | `file: path=/path/to/cache state=absent`        |


Prefer `reloaded` over `restarted` whenever the service supports it — reload is non-disruptive, restart drops connections.
