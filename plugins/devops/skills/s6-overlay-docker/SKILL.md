---
name: s6-overlay-docker
description: >-
  Use s6-overlay (v3) to give a Docker container proper PID 1 init, process
  supervision, and ordered start/stop for one or more services. Use this skill
  whenever the user is writing a Dockerfile that runs more than one process,
  wants a real init that reaps zombies and forwards signals, needs ordered
  initialization or service dependencies in a container, mentions s6,
  s6-overlay, s6-rc, /etc/services.d, /etc/cont-init.d,
  /etc/s6-overlay/s6-rc.d, execline, with-contenv, logutil-service, or asks
  "how do I run nginx and X together in one container", "how do I do
  multi-process containers without supervisord", or how to make a container
  exit cleanly when its main process dies. Also use when migrating from
  s6-overlay v2 to v3, debugging a container that hangs on "s6-rc info
  service starting", troubleshooting "Permission denied" or "exec format
  error" on user scripts, or fixing PATH / with-contenv / environment-variable
  issues inside an s6-supervised container.
---

# s6-overlay in Docker containers

s6-overlay turns a Docker container into a properly init'd Unix-like environment: PID 1 is `s6-svscan`, signals are forwarded, zombies are reaped, and your services are supervised with ordered start/stop. Use it instead of `supervisord`, `bash -c "X & Y & wait"`, or a hand-rolled entrypoint whenever a container legitimately needs more than one process or needs ordered init steps before its main process starts.

This skill targets **s6-overlay v3** (current series, latest ~`3.2.3.0`). v2 is legacy — if you find a project still on v2, see `references/migration.md`.

## When to reach for s6-overlay

Good fits:

- One container, one _purpose_, but that purpose needs multiple processes — nginx + php-fpm, sshd + app, an app + its log shipper, a worker that needs a cron sidecar.
- The container needs ordered init that must finish before the main service starts (run migrations, generate config from env vars, fix permissions on a mounted volume, wait for a cert).
- The main process forks/daemonizes and you want a real PID 1 to reap orphans and propagate `docker stop` cleanly.
- You want automatic, rotated, per-service logs without bolting on a log shipper.

Bad fits — push back if the user is reaching for s6-overlay here:

- The container runs exactly one foreground process that already handles signals well. Just run the binary directly; `tini` is overkill, s6-overlay even more so.
- The user actually wants orchestration across containers (use compose / Kubernetes).
- A serverless / FaaS target that doesn't allow custom init.

## The mental model (read this before writing anything)

1. **`/init` is the entrypoint.** It runs preinit (fix `/run`, fix `/var/run`), then stage 1 (build a supervision tree with `s6-svscan` as PID 1), then stage 2 (run user services via `s6-rc`), then optionally your `CMD`.
2. **Services live as directories**, not config-file entries. A service is a directory whose name _is_ the service name, containing small files (`type`, `run`, `up`, `dependencies.d/`, etc.). You compose behavior by creating files, not by editing one big config.
3. **Two service mechanisms coexist:**
   - **s6-rc** (modern, preferred): `/etc/s6-overlay/s6-rc.d/<name>/` — supports dependencies, oneshots and longruns, pipelines, parallel start.
   - **Legacy `/etc/services.d/<name>/`** (v2-style, still supported): longruns only, no dependencies. Use only when copying old code or for the simplest cases.
4. **`PATH` is reset.** Default is `/command:/usr/bin:/bin`. Host `PATH` is intentionally _not_ imported, even by `with-contenv`. If a service needs another directory, set `PATH` for that service or set the container-wide `PATH` ENV in the Dockerfile.
5. **CMD is optional.** With a CMD: container exits when CMD exits (good for "one main thing + sidecars"). Without a CMD: container runs forever until told to stop (good for pure service hosts).
6. **The container should _die_ when "the thing" dies.** Don't try to make services restart forever and the container live forever — that breaks the Docker ecosystem's failure model. Either run the main service as `CMD`, or supervise it and write a `finish` script that halts the container on failure. The README calls this "The Docker Way".

## The standard Dockerfile pattern

The minimum install is **two tarballs**: noarch (scripts) + arch-specific (binaries). See `assets/Dockerfile.template` for an annotated full version. The skeleton:

```dockerfile
FROM <base-image>

# Pin to a specific version. Don't use "latest" — there is none.
ARG S6_OVERLAY_VERSION=3.2.3.0

# Required to extract .tar.xz on most distros
RUN apt-get update && apt-get install -y --no-install-recommends xz-utils \
    && rm -rf /var/lib/apt/lists/*
# (Alpine: apk add --no-cache xz)

# Install the overlay
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz && rm /tmp/s6-overlay-noarch.tar.xz
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-x86_64.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-x86_64.tar.xz && rm /tmp/s6-overlay-x86_64.tar.xz

# ... install your app, copy service definitions ...
COPY rootfs/ /

ENTRYPOINT ["/init"]
# CMD is optional; set if you want a single foreground process
```

**Always use `-p` on `tar`** (preserve permissions). Without it, services may fail to run.

**Architecture matters.** For multi-arch builds use Docker's `TARGETARCH` and map it (the mapping is _not_ identical):

| `TARGETARCH` | tarball suffix |
| ------------ | -------------- |
| `amd64`      | `x86_64`       |
| `arm64`      | `aarch64`      |
| `arm/v7`     | `arm`          |
| `arm/v6`     | `armhf`        |
| `386`        | `i686`         |
| `riscv64`    | `riscv64`      |
| `s390x`      | `s390x`        |

See the template for a `TARGETARCH`-aware multi-arch build.

## Picking a service shape

Match the user's task to one of these shapes. When in doubt, default to **s6-rc longrun**.

| The user wants…                                                 | Use                                                                         |
| --------------------------------------------------------------- | --------------------------------------------------------------------------- |
| Run one daemon, container exits when it dies                    | `CMD` (no service needed)                                                   |
| Run a daemon + an init step (migrations, config gen, chown)     | s6-rc oneshot for init + `CMD` for daemon, OR s6-rc oneshot + s6-rc longrun |
| Run several daemons that should all stay alive                  | s6-rc longruns, one per daemon                                              |
| One daemon needs another to be up first                         | s6-rc longruns with `dependencies.d/<other-service>`                        |
| Daemon's stdout/stderr should be captured to rotated files      | s6-rc longrun + paired log-consumer longrun (pipeline)                      |
| Just run a script before anything else (legacy / quick & dirty) | `/etc/cont-init.d/NN-script` (executable)                                   |

Service template files are in `assets/service-templates/`. Copy the closest one and edit.

## Writing service files — non-obvious rules

These trip people up. State them upfront, don't make the user discover them by failure.

- **Files must be executable.** `run`, `finish`, and any script referenced by `up`/`down` — `chmod +x` them. Stage 2 _executes_ these, it doesn't `sh`-interpret them. A non-executable file produces "exec format error" or silent skip.
- **`up` and `down` are NOT shell scripts.** They are single-line `execlineb` command lines. Multiple lines using shell `if`/`for`/`&&` _will not work_. Two safe patterns:
  1. Put a one-liner in `up` that invokes a real script: `/etc/s6-overlay/scripts/myinit`.
  2. Write multi-step execline using `if { ... } if { ... } ...` (see `references/services.md`).
- **`type` file must contain exactly `oneshot` or `longrun` or `bundle`**, followed by a newline. Just `echo "longrun" > .../type`.
- **Add `dependencies.d/base` to almost every user service.** Without it, the service can race with the legacy `cont-init.d` and `fix-attrs` services. The README explicitly recommends this.
- **Register the service in the `user` bundle.** Create an empty file at `/etc/s6-overlay/s6-rc.d/user/contents.d/<your-service-name>`. Without this, `s6-rc-compile` knows about your service but `s6-rc` will never start it.
- **For longruns: catch stderr.** Daemons typically log to stderr; s6-log only reads stdout. Start your `run` script with `exec 2>&1` (shell) or `fdmove -c 2 1` (execline) so stderr is captured.
- **`exec` into the final program.** A `run` script that _forks_ its daemon will be supervised on the wrong PID and won't get signals. Always end with `exec <daemon> --foreground ...`. The daemon must run in the foreground; if it daemonizes itself you've defeated the supervisor.
- **`with-contenv` does not export `PATH` from the host.** This is intentional in v3. If your script needs a non-default `PATH`, set it inside the script or via the Dockerfile `ENV PATH=...`.
- **Shebangs are absolute, and v3 ships binaries under `/command`.** Use `#!/command/with-contenv bash` (not `/usr/bin/with-contenv`) unless you've installed the `symlinks` tarball. If you don't know which is present, install the noarch symlinks tarball or stick with `/command`.

## Common pitfalls and how to recognize them in errors

| Symptom                                                                                  | Likely cause                                                                                                                                                                                                 |
| ---------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `s6-overlay-suexec: fatal: child failed to exec` or "exec format error" on a user script | Script not executable, or shebang points to a path that doesn't exist (e.g. `/usr/bin/with-contenv` without the symlinks tarball)                                                                            |
| Container hangs at "s6-rc: info: service X: starting" forever                            | Longrun supports readiness notification (`notification-fd` file present) but daemon never notifies; or `up` script for a oneshot blocks. Tune `S6_CMD_WAIT_FOR_SERVICES_MAXTIME` or remove `notification-fd` |
| "service X: warning: unable to start service: cycle detected"                            | Circular dependency in `dependencies.d/` — service A depends on B which depends on A                                                                                                                         |
| Env vars from Dockerfile `ENV` are missing inside `run` scripts                          | Forgot `with-contenv`. The service env is reset by default; only `with-contenv` re-imports `/run/s6/container_environment/`                                                                                  |
| Empty-string env vars dropped                                                            | Known limitation of `with-contenv` — empty values in the envdir are not exported. Set a sentinel or check for empty in your script                                                                           |
| Container won't boot under Kubernetes; "/run belongs to uid 0 ... insecure"              | Set `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES=1` (yes, that's the real variable name)                                                                                                           |
| Read-only root filesystem fails                                                          | Set `S6_READ_ONLY_ROOT=1`                                                                                                                                                                                    |
| `USER` directive partially breaks things (fix-attrs, logutil-service, syslogd)           | Documented limitation. Use root + drop privileges per-service with `s6-setuidgid` instead of a container-wide `USER`                                                                                         |

For deeper symptoms see `references/troubleshooting.md`.

## Making the container exit cleanly

This is the second-most-common thing people get wrong.

**Case A — main service runs as `CMD`:** Container exits with the CMD's exit code. Nothing more to do. `docker stop` sends SIGTERM to the CMD; the exit code reflects how the CMD handled it.

**Case B — main service runs as a supervised longrun:** By default the container stays up even if the service dies repeatedly. To exit, you must:

1. Write a `finish` script next to `run` (for legacy services.d) or as a sibling `finish` file (for s6-rc longruns).
2. Write the desired exit code to `/run/s6-linux-init-container-results/exitcode`.
3. Call `/run/s6/basedir/bin/halt` to stop the container.

A reusable `finish` script is in `assets/service-templates/longrun-with-finish/`.

## Environment variables that matter

A few control the behavior of the overlay itself. The full list is in `references/env-vars.md`; the ones you'll touch most:

- `S6_BEHAVIOUR_IF_STAGE2_FAILS` — `0` (silent), `1` (warn), `2` (stop the container). For production, `2` is usually what you want.
- `S6_CMD_WAIT_FOR_SERVICES_MAXTIME` — milliseconds the container will wait for services during startup. Default is unlimited (v3.2+). Set a value if you'd rather fail fast on a hung dependency.
- `S6_KEEP_ENV` — `1` to _not_ sanitize the environment between PID 1 and services. Disables `with-contenv` as a no-op (it becomes the identity). Use sparingly.
- `S6_LOGGING` — `0` (default, services log to stdout/stderr), `1` (catch-all logger to `/var/log/s6-uncaught-logs`), `2` (catch-all and silence CMD too).
- `S6_VERBOSITY` — `0` errors only, `2` default (start/stop events), up to `5` debug.
- `S6_READ_ONLY_ROOT` — `1` for read-only root filesystems.

Set them with Dockerfile `ENV` for build-time defaults, or via `docker run -e` for runtime override.

## Workflow when a user asks for help

1. **Confirm v3.** If their existing Dockerfile mentions `s6-overlay-amd64.tar.gz` (note: `amd64`, not `x86_64`; `.tar.gz`, not `.tar.xz`) or absolute paths like `/usr/bin/with-contenv` without the symlinks tarball, they are on v2 or mid-migration. See `references/migration.md`.
2. **Identify the service shape** from the table above. Pick the simplest that fits.
3. **Generate the files**, not just the Dockerfile. The service directory layout _is_ the configuration; show the whole tree.
4. **Add `dependencies.d/base` and a `user/contents.d/` entry** for every s6-rc service. Forgetting these is the most common silent failure.
5. **Make every script executable in the Dockerfile.** `COPY rootfs/ /` followed by `RUN chmod -R +x /etc/s6-overlay/s6-rc.d/*/up /etc/s6-overlay/s6-rc.d/*/down /etc/s6-overlay/scripts/ /etc/cont-init.d/ /etc/services.d/*/run /etc/services.d/*/finish 2>/dev/null || true` is a defensive but safe pattern.
6. **Pick the right exit behavior.** Ask (or infer): should the container die when service X dies? If yes and X is supervised, write a `finish` script.

## Reference files

Load on demand; do not pre-read.

- `references/services.md` — Full mechanics of s6-rc service directories: file-by-file reference for longruns, oneshots, bundles, pipelines, loggers, the `up`/`down` execline language, dependency wiring, the `base`/`user`/`user2` bundles.
- `references/env-vars.md` — Every `S6_*` environment variable with defaults, allowed values, and when you actually need to set it. Read when configuring container behavior or debugging startup.
- `references/migration.md` — v2 → v3 migration: what moved, what's deprecated, path changes (`/var/run/s6/services` → `/run/service`, `/usr/bin/...` → `/command/...`), how `cont-init.d` and `services.d` map to s6-rc. Read when handed legacy code.
- `references/troubleshooting.md` — Decision tree for common boot failures, hangs, permission errors, and signal/exit issues. Read when something is broken.

## Asset files

- `assets/Dockerfile.template` — Annotated, multi-arch Dockerfile with all the standard pieces.
- `assets/service-templates/longrun-basic/` — Simplest supervised daemon.
- `assets/service-templates/longrun-with-deps/` — Daemon that depends on another service.
- `assets/service-templates/longrun-with-finish/` — Daemon whose death exits the container.
- `assets/service-templates/longrun-with-logger/` — Daemon paired with a rotating-file logger (pipeline).
- `assets/service-templates/oneshot-init/` — Initialization that runs once before the longruns.
- `assets/service-templates/oneshot-with-script/` — Oneshot that runs a multi-line shell script (the safe pattern).

The templates come in two layouts:

- `longrun-basic/`, `longrun-with-deps/`, `longrun-with-finish/` and `oneshot-init/` are each one service directory. Copy it to `rootfs/etc/s6-overlay/s6-rc.d/<service-name>/` and register the service with an empty file in `s6-rc.d/user/contents.d/`.
- `longrun-with-logger/` and `oneshot-with-script/` span several directories, so they mirror `/etc/s6-overlay/`. Copy their contents into `rootfs/etc/s6-overlay/`; the `user/contents.d/` entry is included.

Then replace `myapp` everywhere, in file contents as well as file and directory names, edit `run`/`up` or the script, and wire `dependencies.d/`. Every name in `dependencies.d/` must be a service that exists: `longrun-with-deps/` expects the `myapp-init` oneshot from `oneshot-with-script/`.
