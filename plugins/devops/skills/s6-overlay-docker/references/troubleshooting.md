# s6-overlay troubleshooting reference

Open this file when something's broken. Each section starts with a symptom, then likely causes ranked by frequency, then the fix.

The first thing to do for any obscure boot failure is to crank verbosity:

```sh
docker run -e S6_VERBOSITY=5 -e S6_BEHAVIOUR_IF_STAGE2_FAILS=2 ...
```

With `S6_VERBOSITY=5`, the overlay logs every state transition. With `S6_BEHAVIOUR_IF_STAGE2_FAILS=2`, the container dies on the first stage-2 error instead of silently continuing in a half-broken state, so you see the _first_ failure rather than a downstream symptom.

## Container exits immediately with no useful output

**Cause 1:** `xz-utils` (or `xz` on Alpine) is missing, so the tarball didn't extract. `RUN` lines silently "succeeded" because `ADD` does the download regardless.

Fix: install xz before the `RUN tar` lines.

```dockerfile
RUN apt-get update && apt-get install -y --no-install-recommends xz-utils \
    && rm -rf /var/lib/apt/lists/*
# Alpine:  RUN apk add --no-cache xz
```

**Cause 2:** `tar` ran without `-p`. Files exist but are missing the executable bit.

Fix: use `tar -C / -Jxpf ...` (note the `p`). Re-build the image — fixing it at runtime is fragile.

**Cause 3:** The base image is `FROM scratch` or so minimal it lacks `/bin/sh`. The overlay calls shell scripts; it needs a usable `sh`.

Fix: use a base image with at least `busybox` (or use `alpine`/`debian-slim`/`ubuntu`).

## "s6-overlay-suexec: fatal: child failed to exec"

**Cause 1:** A user script is not executable.

Fix: `chmod +x` everything. The defensive Dockerfile pattern:

```dockerfile
COPY rootfs/ /
RUN find /etc/cont-init.d /etc/cont-finish.d /etc/services.d /etc/s6-overlay -type f \
    \( -name run -o -name finish -o -name up -o -name down \
       -o -path '*cont-init.d/*' -o -path '*cont-finish.d/*' \
       -o -path '*/scripts/*' \) \
    -exec chmod +x {} + 2>/dev/null || true
```

**Cause 2:** Shebang points to a binary that isn't installed. Most common: `#!/usr/bin/with-contenv` when the symlinks tarball wasn't installed.

Fix: change shebangs to `#!/command/with-contenv` _or_ install `s6-overlay-symlinks-noarch.tar.xz` and `s6-overlay-symlinks-arch.tar.xz`.

**Cause 3:** Shebang interpreter is a script itself (e.g. `#!/usr/bin/with-contenv /usr/bin/env bash` — Linux treats everything after the interpreter as a single argument).

Fix: `#!/command/with-contenv bash` directly. If you really need `env`-style lookup, call it from inside the script:

```sh
#!/command/with-contenv bash
exec env LANG=C /usr/local/bin/myapp
```

## Hangs at "s6-rc: info: service X: starting"

The boot waits indefinitely for service X to be ready.

**Cause 1:** X has a `notification-fd` file but X doesn't actually send a readiness notification. `s6-rc` will wait forever.

Fix: remove the `notification-fd` file. Without it, "started" means "exec'd", which is good enough for most daemons. Add it back later only when X is patched to support the protocol.

**Cause 2:** X is a oneshot and its `up` script genuinely hangs (e.g. blocking `curl` to a network endpoint that's not reachable).

Fix: read the `up` script. Add a timeout or `&` the blocking call. Don't put long-running checks in a oneshot — make them a separate longrun with a notification-fd, or use `with-retries` from the overlay.

**Cause 3:** X is a oneshot and _its `up`-script's process exits but its grandchild doesn't_. The oneshot only completes when no descendants are alive.

Fix: in the `up`-target script, make sure background daemons are not started (this is what longruns are for). If you really need to start a side process, `s6-setsid -wb -- <cmd>` or similar to detach it.

**Diagnostic:** with `S6_VERBOSITY=5`, the log shows which service is hung. Then `docker exec -it <container> /bin/sh` and inspect `/run/service/<name>/`.

## Hangs at "starting" forever, but only sometimes

Suspect: race condition between a stage-2 oneshot and a service that should depend on it.

**Cause:** Service B uses a file or directory created by service A's `up` script, but B doesn't declare `dependencies.d/A`. Because compilation orders services in parallel where it can, you sometimes win the race and sometimes lose.

Fix: explicitly add `B/dependencies.d/A`. Also ensure `B/dependencies.d/base` is present.

## "service-up: warning: cycle detected"

Two services have circular dependencies.

Fix: look at every `dependencies.d/` directory and draw the DAG. Break the cycle, usually by inverting the dependency direction or factoring out a shared oneshot that both depend on.

## Environment variables from `docker run -e FOO=bar` not visible to my service

**Cause:** Your `run` script doesn't use `with-contenv`. The service environment is sanitized by default.

Fix: either change the shebang to `#!/command/with-contenv sh` (or `bash`), or invoke `with-contenv` inline:

```sh
#!/bin/sh
exec with-contenv /usr/local/bin/myapp
```

In a CMD:

```dockerfile
CMD ["with-contenv", "node", "server.js"]
```

## Empty-string env vars don't make it through

**Cause:** A known limitation: `with-contenv` skips variables whose value is the empty string. The container_environment dir stores them as zero-byte files, and `with-contenv` doesn't export them.

Fix: either use a sentinel (`UNSET`) and check for it in your app, or read the variable directly from `/run/s6/container_environment/VARNAME` in your script:

```sh
if [ -e /run/s6/container_environment/MY_VAR ]; then
  MY_VAR=$(cat /run/s6/container_environment/MY_VAR)
  export MY_VAR
fi
```

## My daemon's logs don't appear in `docker logs`

**Cause 1:** Daemon logs to stderr, but you're piping to a logger that only reads stdout.

Fix: in the daemon's `run`, add `exec 2>&1` (shell) or `fdmove -c 2 1` (execline) before `exec <daemon>`.

**Cause 2:** You have a logger (`producer-for`/`consumer-for`) wired up, so logs go to `/var/log/<svc>/current`, not stdout. By design.

Fix: that's the trade-off. To send logs to _both_ stdout and a file, you'd need a custom `s6-log` script with `+` (stdout) and a directory target, or set `S6_LOGGING=2` to push everything to the catch-all (and lose `docker logs`).

**Cause 3:** `S6_LOGGING=1` or `2` is set, redirecting everything to the catch-all logger.

Fix: unset `S6_LOGGING` (defaults to `0`, which goes to stdout/stderr).

## `docker stop` takes 10+ seconds to actually stop the container

**Cause 1:** A longrun is stuck in `finish` or won't exit on SIGTERM. Docker waits `--time` seconds (default 10) before SIGKILL.

Fix: read your `finish` script for blocking calls. Make sure the daemon respects SIGTERM (or use `down-signal` to send a different signal if the daemon prefers QUIT or USR1). Lower `S6_KILL_GRACETIME` if you want shorter waits.

**Cause 2:** `S6_KILL_FINISH_MAXTIME` is high, and you have many `/etc/cont-finish.d/` scripts.

Fix: parallelize or shorten the cont-finish scripts; the overlay runs them sequentially.

## Container exits with code 111

**Cause:** You're on a pre-3.1.0 s6-overlay. `docker stop` exited 111 by convention in those versions.

Fix: upgrade to v3.1.0+. Or, on the affected version, write the desired code to `/run/s6-linux-init-container-results/exitcode` in a `finish` script.

## "Permission denied" on `/run`, or "/run belongs to uid 0 ... insecure"

**Cause:** Container running as non-root, but `/run` is owned by uid 0 and not group-accessible. Common in Kubernetes pods with security contexts.

Fix path 1 (preferred): make `/run` accessible to the container's uid in the pod/container spec.

Fix path 2 (Kubernetes-specific accepted-insecure): set `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES=1`. Yes that's the actual name.

## "/var/run is not a symlink to /run, fixing it"

That's a notice, not a fatal — preinit fixed it. It happens on some base images that ship `/var/run` as a real directory. Ignore unless followed by an error.

## Read-only root filesystem fails

**Cause:** Stage-2 tries to modify permissions on user-provided files.

Fix:

```dockerfile
ENV S6_READ_ONLY_ROOT=1
```

Make sure `/run` is a writable tmpfs (Docker's default for `--read-only` is to mount one).

## CMD doesn't see Dockerfile `ENV` variables (v3 only)

**Cause:** In v3, the CMD env is sanitized. (v2 behavior was to keep the env, which was a footgun.)

Fix:

```dockerfile
CMD ["with-contenv", "/usr/local/bin/myapp"]
```

Or `ENV S6_CMD_ARG0=with-contenv` and keep the bare CMD.

## Container won't run as a non-root `USER`

**Cause:** s6-overlay has _limited_ USER support. Things that don't work as non-root:

- `fix-attrs` (needs chown to other uids)
- `logutil-service` (drops to nobody — needs initial privilege)
- syslogd-overlay
- Some preinit operations on a read-only `/run`

Fix: keep the container running as root, drop privileges _per service_ using `s6-setuidgid` in the relevant `run` script:

```sh
#!/command/with-contenv sh
exec 2>&1
exec s6-setuidgid myappuser /usr/local/bin/myapp
```

This is the recommended pattern for any container with more than one or two services.

## `with-contenv` in shebang fails on Linux because of multi-arg limit

**Cause:** Linux shebangs treat _everything after the interpreter_ as one argument. `#!/command/with-contenv bash` works because `bash` becomes a single arg to `with-contenv`. But `#!/command/with-contenv /usr/bin/env bash` doesn't — `/usr/bin/env bash` is one arg.

Fix: don't chain interpreters in the shebang. Use `#!/command/with-contenv bash` directly. If you need `env`-based lookup, invoke it from inside the script body.

## "s6-rc-compile: fatal: unable to open service definition directory"

**Cause:** `/etc/s6-overlay/s6-rc.d/` doesn't exist, or there's no `user` bundle inside it.

Fix: ensure the directory tree is created. At minimum:

```sh
mkdir -p /etc/s6-overlay/s6-rc.d/user/contents.d
echo bundle > /etc/s6-overlay/s6-rc.d/user/type
```

An empty `user` bundle is fine — s6-rc will just have no user services to start.

## Image bloated unexpectedly after adding s6-overlay

s6-overlay itself is small (binaries ~6 MB, scripts ~100 KB). Bloat comes from:

1. Not cleaning up `/tmp/s6-overlay-*.tar.xz`. Remove them in the same `RUN` step that extracts them.
2. Adding `apt-get install xz-utils` without `--no-install-recommends` and `rm -rf /var/lib/apt/lists/*` in the same layer.
3. Combining many `ADD/RUN` lines into separate layers each.

Pattern:

```dockerfile
RUN apt-get update \
    && apt-get install -y --no-install-recommends xz-utils \
    && rm -rf /var/lib/apt/lists/*

ARG S6_OVERLAY_VERSION=3.2.3.0
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz /tmp/
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-x86_64.tar.xz /tmp/
RUN tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz \
    && tar -C / -Jxpf /tmp/s6-overlay-x86_64.tar.xz \
    && rm /tmp/s6-overlay-*.tar.xz
```

## Generic next-steps when stuck

1. Set `S6_VERBOSITY=5` and `S6_BEHAVIOUR_IF_STAGE2_FAILS=2`. Re-run.
2. `docker run -it --entrypoint /bin/sh <image>` and inspect the file tree. Most v3 problems are file-tree problems — missing executable bit, missing `type` file, missing `dependencies.d/base`, missing `user/contents.d/<name>`.
3. Check the upstream issues — `https://github.com/just-containers/s6-overlay/issues`. Real bugs do happen, especially with new base images or new architectures.
4. If you can reproduce minimally, file an issue with a tiny Dockerfile. The maintainers respond well to those.
