# s6-overlay environment variables — full reference

These environment variables tune the overlay's startup, shutdown, logging, and security behavior. Set them as Dockerfile `ENV` for build-time defaults, or pass `-e VAR=value` at `docker run` to override per-instance.

The container's own services don't see these variables by default (the env is sanitized between PID 1 and the services); the overlay reads them itself. If you need the _application_ to see them too, that's fine — just declare them as `ENV` in the Dockerfile or pass them with `-e` and use `with-contenv` in the relevant `run` script.

## Boot-time control

### `S6_BEHAVIOUR_IF_STAGE2_FAILS`

Default: `0`. What to do if any stage-2 step fails — failing `cont-init.d` script, failing fix-attrs, oneshot up script that exits nonzero, longrun that's supposed to be ready but isn't within the timeout, or a failing `S6_STAGE2_HOOK`.

- `0` — Silent. Container boots anyway. _Bad default for production_.
- `1` — Warn loudly but continue.
- `2` — Stop the container.

**Production recommendation: `2`.** A container that boots in a known-broken state is almost always worse than one that exits immediately.

### `S6_CMD_WAIT_FOR_SERVICES_MAXTIME`

Default: `0` (unlimited, since v3.2.0). Max time (ms) the boot sequence will wait for stage-2 services to start before proceeding to CMD. Includes `cont-init.d` and the `legacy-services` step.

Earlier versions defaulted to `5000`, which caused more spurious failures than it caught — that's why it's `0` now. Set a finite value if you want fail-fast behavior on a wedged dependency (e.g. a service that hangs because a sidecar database isn't reachable).

### `S6_CMD_WAIT_FOR_SERVICES`

Default: `0`. If nonzero, the boot sequence waits for legacy `/etc/services.d` longruns to be ready (not just started) before launching CMD. Only meaningful when those services declare a `notification-fd`. s6-rc services don't need this flag — readiness is handled correctly by default.

### `S6_SERVICES_READYTIME`

Default: `50` (ms). Time to sleep between starting legacy `/etc/services.d` services and checking their readiness, to work around an unavoidable race in that mechanism. Increase if you see `s6-svwait: fatal: unable to s6_svstatus_read: No such file or directory`. Not needed for s6-rc services.

### `S6_STAGE2_HOOK`

Default: unset. If set, the variable's value is `eval`'d as a shell snippet very early in stage 2, before any service starts. Use it to dynamically generate service definitions from runtime info, or to patch the service tree. Misuse here can prevent the container from booting and is a security risk if the value comes from outside — be careful.

## Environment passthrough

### `S6_KEEP_ENV`

Default: `0`. By default, the supervision tree is given a _sanitized_ environment, and the original env vars from `docker run` / Dockerfile `ENV` are stored in `/run/s6/container_environment/` to be re-imported by `with-contenv`. Set `S6_KEEP_ENV=1` to keep the original env throughout — at that point `with-contenv` is a no-op.

This sounds convenient, but the sanitized-by-default behavior catches accidental env-var leakage (host PATH, weird locale settings, terminal vars, container manager artifacts). Keep it unless you have a specific compatibility need.

### `PATH`

Default: `/command:/usr/bin:/bin`. Every service in the container gets this PATH (subject to `with-contenv`). If you `ENV PATH=...` in the Dockerfile, the overlay merges your additions with `/command`, `/usr/bin`, `/bin` (they're always present).

**The host's PATH is intentionally not imported even with `with-contenv`.** This is a v3 security fix — previous versions did import it, and that was a mistake. If your services need additional paths, set `PATH` via Dockerfile `ENV`.

## Logging

### `S6_LOGGING`

Default: `0`. Where service stdout/stderr goes.

- `0` — stdout/stderr (standard Docker behavior; logs appear in `docker logs`).
- `1` — Catch-all logger writes to `/var/log/s6-uncaught-logs/`. CMD output still goes to stdout/stderr.
- `2` — Catch-all logger writes everything, including CMD output. Nothing goes to stdout/stderr.

`0` is what you usually want; modern logging stacks expect container stdout. Set `1` or `2` only when something downstream really can't handle stdout volume.

### `S6_CATCHALL_USER`

Default: unset (catch-all logger runs as root). If set to a username that exists in `/etc/passwd`, the catch-all logger drops to that user. Only meaningful with `S6_LOGGING=1` or `2`.

### `S6_LOGGING_SCRIPT`

Default: `n20 s1000000 T`. The s6-log script applied by `logutil-service` and by the catch-all logger. The default means: 20 archived files, rotate at ~1MB, prepend ISO8601 timestamp.

Common adjustments:

- `n10 s10000000 T` — fewer, larger files (10 × 10MB).
- `n5 S100000000 T` — even chunkier; total disk budget capped.
- omit `T` — no timestamps (your daemon might already do them).

Full grammar in the `s6-log` man page; the leading directives are the `n`, `s`, and `T` selectors.

### `S6_VERBOSITY`

Default: `2`. Verbosity of `s6-rc` (and a few other overlay tools) at boot and shutdown.

- `0` — errors only
- `1` — errors + warnings
- `2` — start/stop events for each service (default; useful)
- `3`–`5` — increasing debug noise

For production, `1` is reasonable. `0` makes troubleshooting harder; `3+` is for development.

## Shutdown / CMD handling

### `S6_KILL_GRACETIME`

Default: `3000` (ms). After the shutdown sequence sends SIGTERM to all remaining processes, how long to wait before sending SIGKILL.

### `S6_SERVICES_GRACETIME`

Default: `3000` (ms). After sending SIGTERM to legacy `/etc/services.d` longruns at shutdown, how long to wait for them to exit cleanly.

### `S6_KILL_FINISH_MAXTIME`

Default: `5000` (ms). Max time the shutdown sequence will give each `/etc/cont-finish.d` script before SIGKILL. Scripts run sequentially, so a slow cont-finish.d can add up.

### `S6_SYNC_DISKS`

Default: `0`. If `1`, `sync(2)` is called before the container exits. In Docker this usually syncs _all host filesystems_, which is almost always not what you want. Leave at `0`.

### `S6_CMD_ARG0`

Default: unset. If set, its value is prepended to whatever `CMD` Docker passes. Use this when retrofitting s6-overlay onto an image whose entrypoint used to be a single binary — set `S6_CMD_ARG0=/that/binary` and existing `docker run image -- args` invocations keep working.

### `S6_CMD_USE_TERMINAL`

Default: `0`. Set to `1` if your CMD needs a real terminal (interactive shells, REPLs) _and_ `S6_LOGGING` is nonzero. Without this, the CMD's stdout/stderr go through pipes to the catch-all logger and `isatty()` returns false.

### `S6_CMD_RECEIVE_SIGNALS`

Default: `0`. By default, signals sent to the container (e.g. via `docker stop`) go to PID 1 — `s6-svscan` — which triggers the full shutdown sequence. With `S6_CMD_RECEIVE_SIGNALS=1`, certain signals (TERM, QUIT, INT, USR1, USR2, PWR, WINCH) are forwarded to the CMD instead.

When you'd want this: a CMD that has its own elaborate signal handling (e.g. a database that wants SIGUSR1 to rotate logs, or a web server that wants SIGQUIT for graceful shutdown). When you wouldn't: interactive CMDs, because Ctrl-C in `docker run -it` will now go to your daemon instead of triggering normal shutdown.

## Filesystem / hardening

### `S6_READ_ONLY_ROOT`

Default: `0`. Set to `1` when running with `--read-only`. The overlay then refrains from writing to `/etc/...` and copies user-provided initialization scripts into a tmpfs-backed work area first.

You still need `/run` writable (a tmpfs); Docker provides that by default with `--read-only`.

### `S6_FIX_ATTRS_HIDDEN`

Default: `0`. Whether `fix-attrs.d` rules apply recursively to dotfiles. Set to `1` if you have hidden files inside a mounted volume that need their perms fixed.

(Note: `fix-attrs.d` is deprecated. Prefer fixing permissions in the Dockerfile, at image build time. Volumes mounted at runtime are a different story; see `references/troubleshooting.md` for advice on volume permission handling.)

### `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES`

Default: `0`. The variable name is the documentation: some Kubernetes setups mount `/run` as world-writable owned by uid 0 even when the container runs as a non-root user. That's insecure but Kubernetes enforces isolation by other means. Without this variable, the overlay refuses to boot in that configuration; set it to `1` to override and accept the warning.

Don't set this in non-Kubernetes environments. It exists as a deliberately ugly name precisely to be hard to set by accident.

### `S6_WAIT_FOR_CLOSING_FD`

Default: `0`. Container-manager synchronization protocol. If set to ≥ 3, names a file descriptor that the container manager keeps open until the container is allowed to proceed past preinit; the overlay blocks reading on it until it hits EOF. Some Docker and systemd setups use this; most don't. Leave at `0` unless your container manager's docs specifically say to use it.

## Compatibility-only / rarely needed

### `S6_RUNTIME_PROFILE`

Default: unset. If set to `foo`, the overlay reads `/etc/cont-profile.d/foo/` instead of `/etc/`. Use for swapping in different sets of init scripts and services for different deployments of the same image (e.g. `production` vs `staging`).

## Quick reference — which variables to set when

**Production, single-service container with a CMD:**

```dockerfile
ENV S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_VERBOSITY=1
```

**Production, multi-service container, supervised main service:**

```dockerfile
ENV S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_CMD_WAIT_FOR_SERVICES_MAXTIME=30000 \
    S6_VERBOSITY=1
```

**Read-only root filesystem:**

```dockerfile
ENV S6_READ_ONLY_ROOT=1 \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2
```

**Kubernetes with restrictive security context:**

```yaml
env:
  - name: S6_BEHAVIOUR_IF_STAGE2_FAILS
    value: "2"
  - name: S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES
    value: "1" # only if you actually see the world-writable /run warning
```

**Debugging a container that won't boot:**

```sh
docker run -e S6_VERBOSITY=5 -e S6_BEHAVIOUR_IF_STAGE2_FAILS=2 ...
```
