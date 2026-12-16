# s6-overlay v2 → v3 migration reference

Use this file when you're handed an existing Dockerfile or repo that uses v2-era s6-overlay and you need to bring it up to v3, or when a user says "this used to work" and the failure mode looks v3-related.

## How to tell which version you're looking at

Tell-tale signs of **v2** (anything `1.x` or `2.x`):

- Tarball filename like `s6-overlay-amd64.tar.gz` (gz, not xz) or architectures named `aarch64` _embedded_ in the filename rather than separated.
- Single tarball install — `ADD <url>/s6-overlay-amd64.tar.gz /tmp && tar -xzf ...`.
- Shebangs `#!/usr/bin/with-contenv` or `#!/usr/bin/execlineb` with no symlinks tarball involved.
- References to `/var/run/s6/services/...` or `s6-svscanctl -t /var/run/s6/services`.
- README/docs link to `s6-overlay-builder` or similar.

Tell-tale signs of **v3**:

- Two tarballs: `s6-overlay-noarch.tar.xz` + `s6-overlay-<arch>.tar.xz`.
- `.tar.xz`, not `.tar.gz` (and you need `xz-utils` to extract).
- `#!/command/with-contenv` style shebangs.
- Directories `/etc/s6-overlay/s6-rc.d/` and `/etc/s6-overlay/s6-rc.d/user/contents.d/`.

## What stayed the same

These v2 patterns still work in v3 — they're labeled "legacy" but supported:

- `/etc/cont-init.d/NN-script` — sequentially run init scripts.
- `/etc/cont-finish.d/NN-script` — sequentially run cleanup scripts at shutdown.
- `/etc/services.d/<name>/run` — supervised longrun.
- `/etc/services.d/<name>/finish` — finish script for the longrun.
- `/etc/fix-attrs.d/NN-file` — permission fixes (now deprecated; see below).
- `ENTRYPOINT ["/init"]`.
- The `with-contenv` and `s6-setuidgid` / `s6-envuidgid` / `s6-applyuidgid` helpers.
- The `S6_*` environment variable names (mostly — `S6_KILL_GRACETIME` and friends still apply).

If a v2 Dockerfile is doing only the above, the v3 migration can be just the install lines (see below) plus possibly some shebang updates.

## What changed (and what to do about it)

### Install: one tarball → two tarballs

**v2:**

```dockerfile
ADD https://github.com/just-containers/s6-overlay/releases/download/v2.2.0.3/s6-overlay-amd64.tar.gz /tmp/
RUN tar xzf /tmp/s6-overlay-amd64.tar.gz -C / && rm /tmp/s6-overlay-amd64.tar.gz
```

**v3:**

```dockerfile
ARG S6_OVERLAY_VERSION=3.2.3.0

RUN apt-get update && apt-get install -y --no-install-recommends xz-utils \
    && rm -rf /var/lib/apt/lists/*
# Alpine: RUN apk add --no-cache xz

ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz && rm /tmp/s6-overlay-noarch.tar.xz
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-x86_64.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-x86_64.tar.xz && rm /tmp/s6-overlay-x86_64.tar.xz
```

Note also: **arch naming changed.** v2 used Docker-style names (`amd64`, `arm64`); v3 uses gcc-style names (`x86_64`, `aarch64`). See the table in `SKILL.md` for the mapping.

### Binary locations

v2 put binaries in `/usr/bin/` directly. v3 puts them in `/command/` (and an optional symlinks tarball adds `/usr/bin/` symlinks for backward compatibility).

| v2 path                 | v3 path                 |
| ----------------------- | ----------------------- |
| `/usr/bin/with-contenv` | `/command/with-contenv` |
| `/usr/bin/execlineb`    | `/command/execlineb`    |
| `/usr/bin/s6-svc`       | `/command/s6-svc`       |
| `/usr/bin/s6-setuidgid` | `/command/s6-setuidgid` |

In v3, **`PATH` is set to `/command:/usr/bin:/bin`**, so `with-contenv` etc. resolve correctly at the command line and in shell scripts that use them by name.

**Shebangs need updating, though** — shebangs require absolute paths. Either:

- Update each shebang: `#!/usr/bin/with-contenv bash` → `#!/command/with-contenv bash`.
- _Or_ install the symlinks tarballs so the v2 paths keep working:
  ```dockerfile
  ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-symlinks-noarch.tar.xz /tmp
  RUN tar -C / -Jxpf /tmp/s6-overlay-symlinks-noarch.tar.xz && rm /tmp/s6-overlay-symlinks-noarch.tar.xz
  ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-symlinks-arch.tar.xz /tmp
  RUN tar -C / -Jxpf /tmp/s6-overlay-symlinks-arch.tar.xz && rm /tmp/s6-overlay-symlinks-arch.tar.xz
  ```

Updating the shebangs is the cleaner long-term path; symlinks are the "ship the migration in two PRs" option.

### Supervision tree moved

v2 services were addressable at `/var/run/s6/services/`. v3 services live at `/run/service/`. The most common place this matters is scripts that try to `s6-svscanctl -t` or `s6-svc` against a path:

```sh
# v2
s6-svscanctl -t /var/run/s6/services

# v3 — DON'T DO THIS to stop the container
# Use /run/s6/basedir/bin/halt instead
/run/s6/basedir/bin/halt
```

In v3, **don't try to stop the supervision tree manually**. Use `/run/s6/basedir/bin/halt` to exit the container cleanly.

### User scripts must be executable

v2 sometimes interpreted scripts via `sh`. v3 _executes_ them. Make sure `chmod +x` is run on everything in `/etc/cont-init.d/`, `/etc/cont-finish.d/`, `/etc/services.d/*/run`, `/etc/services.d/*/finish`, and anything referenced by `up`/`down`. A defensive line in the Dockerfile:

```dockerfile
RUN find /etc/cont-init.d /etc/cont-finish.d /etc/services.d /etc/s6-overlay -type f \
    \( -name run -o -name finish -o -path '*cont-init.d/*' -o -path '*cont-finish.d/*' \) \
    -exec chmod +x {} +
```

### CMD environment

In v2 the CMD was run with the container environment by default. In v3 the CMD's environment is sanitized; if the CMD relies on Dockerfile `ENV` vars, prepend `with-contenv`:

```dockerfile
# v3: ensure CMD sees the env
CMD ["with-contenv", "node", "server.js"]

# Or set S6_CMD_ARG0 if you really want bare CMD invocations to be wrapped:
ENV S6_CMD_ARG0="with-contenv node"
CMD ["server.js"]
```

### Default startup timeout removed

v2 and pre-3.2 v3 enforced a global 5-second startup timeout. v3.2+ removed it because too many legitimate slow starts were getting killed. If your container relied on the timeout to detect hangs, set `S6_CMD_WAIT_FOR_SERVICES_MAXTIME` explicitly.

### `socklog-overlay` → `syslogd-overlay`

The old separate `socklog-overlay` project is gone. v3 ships a `syslogd-overlay-noarch.tar.xz` tarball that provides equivalent syslog emulation, with logs going to subdirectories of `/var/log/syslogd/` (e.g. `/var/log/syslogd/messages/current`).

```dockerfile
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/syslogd-overlay-noarch.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/syslogd-overlay-noarch.tar.xz && rm /tmp/syslogd-overlay-noarch.tar.xz
```

Note: syslogd-overlay doesn't work with the `USER` directive (requires uid changes).

### `justc-envdir` removed

v3 doesn't ship `justc-envdir` anymore. `with-contenv` now uses `s6-envdir -L` with unlimited length, so the use case is covered, but if any legacy code calls `justc-envdir` directly it needs to change to `s6-envdir -L`.

### `fix-attrs` is deprecated

`/etc/fix-attrs.d/` still works, but the project explicitly discourages it. Reasons:

- Ownership/permissions are better set at image build time (in the Dockerfile) than at every container start.
- Doesn't work when running as non-root user.
- Adds boot time.

Replace `fix-attrs` lines with `RUN chown ... && chmod ...` in the Dockerfile when possible. For volumes mounted at runtime, switch to a oneshot service that's small and targeted (only the volume mount points, not whole trees).

### `S6_LOGGING` exit code changed

In v3 versions before 3.1.0, `docker stop` would result in container exit code 111. Now it returns 0 (or whatever `/run/s6-linux-init-container-results/exitcode` contains). Health checks and CI systems that were expecting 111 need updating.

## Recommended migration order

If you're handed a v2 image to modernize, do it in this sequence to limit thrash:

1. **Pin a v3 version, update the install lines** to the two-tarball form. Bump xz-utils install. Verify the container at least starts.
2. **Add the symlinks tarballs.** This keeps existing shebangs working.
3. **Make all scripts executable** in the Dockerfile if you can't audit them all.
4. **Test:** does the existing service set work? Most v2 setups using only `/etc/cont-init.d` and `/etc/services.d` will work here.
5. **Optional: drop symlinks tarballs and update shebangs** to `/command/...`. Smaller image, cleaner.
6. **Optional: migrate services to s6-rc.** Only do this if you're adding dependencies, pipelines, or need readiness; otherwise the legacy directories are fine indefinitely.

If at step 4 things break, the failure usually points to one of: read-only root needing `S6_READ_ONLY_ROOT=1`, USER directive incompatibility, or a script that wasn't marked executable.

## v3 → newer-v3 micro-migrations

A few patch-version notes that bite people:

- **v3.0.0.0**: Major rewrite from v2; baseline for this document.
- **v3.1.0.0**: PATH no longer comes from `/etc/s6-overlay/config/global_path`. Set PATH via Dockerfile `ENV` instead. `justc-envdir` removed. `docker stop` exit code changed from 111 to 0.
- **v3.2.0.0**: Default startup timeout removed (set `S6_CMD_WAIT_FOR_SERVICES_MAXTIME` if you want it). Unprivileged configs (Kubernetes) more widely supported.
- **v3.2.1.0**: `S6_YES_I_WANT_A_WORLD_WRITABLE_RUN_BECAUSE_KUBERNETES` added for hostile Kubernetes setups.
