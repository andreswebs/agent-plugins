# s6-rc service definitions — full reference

This file is the detailed mechanics of s6-rc service directories under `/etc/s6-overlay/s6-rc.d/`. The top-level `SKILL.md` gives you the mental model and decision table; this file is what to consult when you actually need to wire something up.

## Table of contents

- [Directory layout](#directory-layout)
- [The `type` file](#the-type-file)
- [Longruns](#longruns)
- [Oneshots](#oneshots)
- [Bundles](#bundles)
- [Dependencies](#dependencies)
- [Registering services — the `user` bundle](#registering-services--the-user-bundle)
- [The `base` bundle and why your service should depend on it](#the-base-bundle)
- [Loggers and pipelines](#loggers-and-pipelines)
- [The `up` / `down` execline mini-language](#the-up--down-execline-mini-language)
- [`run` and `finish` scripts for longruns](#run-and-finish-scripts-for-longruns)
- [Readiness notification](#readiness-notification)
- [Service-specific timeouts](#service-specific-timeouts)
- [Putting it all together — annotated examples](#putting-it-all-together)

## Directory layout

Every service is one directory under `/etc/s6-overlay/s6-rc.d/`. The directory name is the service name. Inside it, small text files declare what the service is and how it behaves.

```
/etc/s6-overlay/s6-rc.d/
├── user/                          # The bundle of services to start at boot
│   ├── type                       # contains: bundle
│   └── contents.d/
│       ├── myapp                  # empty file — names a service to include
│       └── myapp-log
├── user2/                         # Bundle that starts AFTER legacy /etc/services.d
│   ├── type
│   └── contents.d/
├── myapp/                         # A longrun service
│   ├── type                       # contains: longrun
│   ├── run                        # executable; the daemon
│   ├── finish                     # optional; runs when daemon exits
│   ├── notification-fd            # optional; readiness fd
│   ├── dependencies.d/
│   │   ├── base                   # almost always present
│   │   └── myapp-init             # depends on the init oneshot
│   ├── producer-for               # optional; for log pipelines
│   └── timeout-up                 # optional; service-specific timeout
├── myapp-init/                    # A oneshot
│   ├── type                       # contains: oneshot
│   ├── up                         # one-line execline; the action
│   ├── down                       # optional one-line execline; the undo
│   └── dependencies.d/
│       └── base
└── myapp-log/                     # The logger for myapp
    ├── type                       # contains: longrun
    ├── run
    ├── consumer-for               # contains: myapp
    ├── pipeline-name              # contains: myapp-pipeline
    └── dependencies.d/
        └── base
```

Names cannot contain `/` or newline. Stick to lowercase, digits, `-`, `_`. Names starting with `s6rc-` or `s6-rc-` are reserved.

## The `type` file

A single line: `longrun`, `oneshot`, or `bundle`, terminated by a newline. Create it with:

```sh
echo longrun > /etc/s6-overlay/s6-rc.d/myapp/type
```

If `type` is missing, malformed, or names something else, `s6-rc-compile` fails at container start.

## Longruns

A longrun supervises a long-lived process. Mandatory: `type` = `longrun`, and a `run` executable file. Optional: `finish`, `notification-fd`, `timeout-kill`, `timeout-finish`, `max-death-tally`, `down-signal`, plus `data/` and `env/` subdirectories (copied verbatim into the runtime service directory).

Minimum example:

```
myapp/
├── type           # longrun
└── run            # executable
```

`run`:

```sh
#!/command/with-contenv sh
exec 2>&1
exec /usr/local/bin/mydaemon --foreground
```

Why each line:

- `#!/command/with-contenv sh` — re-imports the container environment (Dockerfile `ENV` and `docker run -e` variables). Use `#!/bin/sh` if you don't need the env, but most services do.
- `exec 2>&1` — redirects stderr to stdout so a logger pipeline can capture it. Daemons typically write logs to stderr.
- `exec mydaemon` — replaces the shell with the daemon. **No `&`, no backgrounding.** The daemon becomes PID-N and `s6-supervise` watches it directly. If you forget `exec`, you're supervising a shell that has a daemon as a child — signals won't propagate correctly and zombie cleanup gets weird.

The daemon **must run in the foreground**. Many daemons have an option for this (`--foreground`, `-D`, `daemon off;` for nginx, `-F` for postfix, etc.).

## Oneshots

A oneshot runs once on the way up, optionally once on the way down. Mandatory: `type` = `oneshot` and `up`. Optional: `down`.

```
myapp-init/
├── type    # oneshot
├── up      # one-line execline
└── down    # optional one-line execline
```

**`up` is NOT a shell script.** It is a single execline command line. The file content is parsed once, tokens are arguments. If you write multiple lines of shell-flavored code there, it will not work the way you expect.

Two correct patterns:

**Pattern 1 — delegate to a real script (recommended for anything non-trivial):**

`up`:

```
/etc/s6-overlay/scripts/myapp-init
```

`/etc/s6-overlay/scripts/myapp-init` (chmod +x):

```sh
#!/command/with-contenv sh
set -e

mkdir -p /var/lib/myapp
chown myapp:myapp /var/lib/myapp
chmod 0750 /var/lib/myapp
```

**Pattern 2 — chain in execline (concise for 2–4 simple ops):**

`up`:

```
if { mkdir -p /var/lib/myapp }
if { s6-chown -u myapp -g myapp /var/lib/myapp }
s6-chmod 0750 /var/lib/myapp
```

Here `if { ... }` runs the command, aborts the chain on nonzero exit, and falls through on zero. The last command is just bare (no `if`). This is one logical line that happens to be wrapped for readability; execline tokenizes whitespace-and-newline-separated tokens.

A reader's mistake to watch for: when in doubt, use Pattern 1. The execline language is concise but its semantics are unfamiliar — almost nothing behaves like POSIX shell.

## Bundles

A bundle is a named group of services. Mandatory: `type` = `bundle`, and a `contents.d/` directory containing empty files whose _names_ are member services. Bundles can contain other bundles.

```
mybundle/
├── type            # bundle
└── contents.d/
    ├── myapp       # empty
    ├── myapp-log   # empty
    └── myapp-init  # empty
```

s6-overlay ships with predefined bundles: `user`, `user2`, `base`, `top`. You add to them by creating files under their `contents.d/`.

## Dependencies

A service B depends on a service A by having an empty file `B/dependencies.d/A`. `s6-rc` then guarantees A is up before B starts, and B is down before A stops.

```sh
mkdir -p /etc/s6-overlay/s6-rc.d/myapp/dependencies.d
touch /etc/s6-overlay/s6-rc.d/myapp/dependencies.d/myapp-init
touch /etc/s6-overlay/s6-rc.d/myapp/dependencies.d/base
```

Dependencies are AND-only and must form a DAG. A circular dependency makes `s6-rc-compile` fail at container start with "cycle detected".

If you depend on a bundle, you transitively depend on every service the bundle contains.

## Registering services — the `user` bundle

A service that exists on disk is not automatically started. You must add it to the `user` bundle (or `user2`):

```sh
touch /etc/s6-overlay/s6-rc.d/user/contents.d/myapp
```

If only the logger end of a pipeline is in `user`, both ends start (the longrun-pipeline logic pulls in producers). For non-pipeline services, every service you want started needs its own entry in `contents.d/`.

`user` vs `user2`:

- `user` services start in parallel with whatever order their dependencies dictate. They start _before_ the legacy `/etc/services.d/` longruns.
- `user2` services start _after_ `/etc/services.d/`. To put a service in `user2`, register it there AND add `dependencies.d/legacy-services`. Most people don't need `user2`.

## The `base` bundle

`base` is shipped by s6-overlay and bundles the internal services that run `fix-attrs` and `legacy-cont-init`. **Add `dependencies.d/base` to every user service** unless you have a specific reason not to. Without it, your service can race with `/etc/cont-init.d` scripts and `fix-attrs.d` and start before they've finished.

```sh
mkdir -p /etc/s6-overlay/s6-rc.d/myapp/dependencies.d
touch    /etc/s6-overlay/s6-rc.d/myapp/dependencies.d/base
```

## Loggers and pipelines

A logger is a separate longrun service that consumes the stdout of another longrun. The pair is called a _pipeline_. Pipelines have three advantages over no logger:

1. The daemon's output is captured and persisted to disk in a directory.
2. The output is automatically rotated.
3. The logger drops privileges to `nobody` — even if the producer runs as root.

**The four files that make a pipeline:**

| File on producer | Contents               | Effect                                        |
| ---------------- | ---------------------- | --------------------------------------------- |
| (none extra)     | —                      | Producer is a normal longrun                  |
| `producer-for`   | name of logger service | Declares this longrun produces for `<logger>` |

| File on logger  | Contents                 | Effect                                                                                                |
| --------------- | ------------------------ | ----------------------------------------------------------------------------------------------------- |
| `consumer-for`  | name of producer service | Declares this longrun consumes from `<producer>`                                                      |
| `pipeline-name` | name to assign           | Creates a bundle for the whole pipeline; register _this_ name in `user/contents.d/` to start the pair |

Concrete example for service `myapp`:

```
myapp/
├── type                          # longrun
├── run                           # the daemon (no `exec 2>&1` needed — stdout goes to logger)
├── dependencies.d/base
└── producer-for                  # contains: myapp-log

myapp-log/
├── type                          # longrun
├── run                           # exec logutil-service /var/log/myapp
├── dependencies.d/
│   ├── base
│   └── myapp-log-prepare         # the oneshot below
├── consumer-for                  # contains: myapp
└── pipeline-name                 # contains: myapp-pipeline

myapp-log-prepare/
├── type                          # oneshot
├── up                            # /etc/s6-overlay/scripts/myapp-log-prepare
└── dependencies.d/base

user/contents.d/myapp-pipeline    # empty — registers the pipeline (both ends)
```

The logger `run`:

```sh
#!/command/with-contenv sh
exec logutil-service /var/log/myapp
```

`logutil-service` is a wrapper around `s6-log`. Default rotation is "20 files of ~1MB, ISO8601 timestamps". Override globally with the `S6_LOGGING_SCRIPT` env var (default: `n20 s1000000 T`).

The prepare oneshot makes `/var/log/myapp` writable by the `nobody` user that `logutil-service` drops privileges to:

`myapp-log-prepare/up`:

```
/etc/s6-overlay/scripts/myapp-log-prepare
```

`/etc/s6-overlay/scripts/myapp-log-prepare` (chmod +x):

```sh
#!/bin/sh -e
mkdir -p /var/log/myapp
chown nobody:nogroup /var/log/myapp
chmod 02755 /var/log/myapp
```

When the producer logs to stderr (most daemons do), redirect on the _daemon_ side, not the logger side:

```sh
#!/command/with-contenv sh
exec 2>&1                # capture stderr -> stdout -> pipeline
exec /usr/local/bin/myd  # daemon foreground
```

## The `up` / `down` execline mini-language

The `up` and `down` files are passed to `execlineb` and interpreted as a single command line. Whitespace (including newlines) tokenizes; braces group; commands chain via execline operators.

Useful constructs:

| What                                     | Syntax                                                      |
| ---------------------------------------- | ----------------------------------------------------------- |
| Run a command, fail the chain on nonzero | `if { command args }`                                       |
| Run a command, fail the chain on _zero_  | `if -n { command args }`                                    |
| Run, ignore exit                         | `foreground { command args }` (still chains)                |
| If-then-else                             | `ifelse { test } { then-cmd } else-cmd`                     |
| Import env var                           | `importas NAME ENVDIR_KEY` (rare; you usually invoke shell) |
| Final command (no chaining)              | bare command at end                                         |

If you need anything more complicated, don't write it in `up` — invoke a real shell script and write _that_ in `sh` or `bash`.

Common mistake: writing newlines as statement separators. They are token separators. `if { mkdir -p /x } if { chown user /x } chmod 0755 /x` is one logical command line whether it's on one screen line or three.

## `run` and `finish` scripts for longruns

`run` is mandatory, `finish` is optional.

`run` is invoked by `s6-supervise` whenever the service should be up. It must `exec` the daemon. It is **not** restarted by `s6-supervise` if it exits successfully — well, it is, but supervision keeps trying. If you want a daemon to actually stop being restarted, make it fail consistently and add a `finish` that halts the container.

`finish` is invoked whenever the daemon exits (clean or crashed). It receives two arguments:

- `$1` — exit code of the daemon, or `256` if killed by an uncaught signal.
- `$2` — signal number (only meaningful if `$1` is `256`).

A `finish` for "kill the container if the daemon dies":

```sh
#!/bin/sh
# /etc/s6-overlay/s6-rc.d/myapp/finish
if [ "$1" = "256" ]; then
  echo $((128 + $2)) > /run/s6-linux-init-container-results/exitcode
else
  echo "$1" > /run/s6-linux-init-container-results/exitcode
fi
exec /run/s6/basedir/bin/halt
```

`finish` for "only halt on real crashes (nonzero, not signal)":

```sh
#!/command/execlineb -S1
if { eltest ${1} -ne 0 -a ${1} -ne 256 }
/run/s6/basedir/bin/halt
```

## Readiness notification

If your daemon supports the s6 readiness protocol, write a file `notification-fd` containing the fd number it writes the ready byte on (often `3`). `s6-supervise` will then wait until the daemon notifies before considering it "ready", and downstream `dependencies.d/` consumers won't start until then.

```
myapp/
└── notification-fd       # contains: 3
```

If the daemon does NOT support readiness, omit `notification-fd`. With `s6-rc`, "started" = "the run script has been exec'd" — there's no race condition like there is with legacy `/etc/services.d` (which is why the README pushes people toward s6-rc).

The daemon needs an option to use this protocol — e.g., a homegrown daemon writing `"\n"` to fd 3 then `close(3)`. For third-party daemons that don't support it, don't add `notification-fd`.

## Service-specific timeouts

Place a single integer (milliseconds) in these files inside a longrun's definition directory:

| File              | Meaning                                                                      |
| ----------------- | ---------------------------------------------------------------------------- |
| `timeout-up`      | Max wait for the daemon to become ready. `0` = forever (default).            |
| `timeout-down`    | Max wait for the daemon to exit cleanly after a stop signal.                 |
| `timeout-kill`    | Send SIGKILL after this many ms if SIGTERM didn't work.                      |
| `timeout-finish`  | Max time the `finish` script may run.                                        |
| `max-death-tally` | How many recent deaths to remember (default 100).                            |
| `down-signal`     | Signal name to send for stop (default TERM). E.g. `QUIT` for nginx graceful. |

## Putting it all together

### Example 1: an init oneshot + a daemon

`/etc/s6-overlay/s6-rc.d/myapp-init/type`:

```
oneshot
```

`/etc/s6-overlay/s6-rc.d/myapp-init/up`:

```
/etc/s6-overlay/scripts/myapp-init
```

`/etc/s6-overlay/s6-rc.d/myapp-init/dependencies.d/base` — empty file.

`/etc/s6-overlay/scripts/myapp-init` (chmod +x):

```sh
#!/command/with-contenv sh
set -e
mkdir -p /var/lib/myapp /var/log/myapp
chown -R myapp:myapp /var/lib/myapp /var/log/myapp
envsubst < /etc/myapp/config.tmpl > /etc/myapp/config.yaml
```

`/etc/s6-overlay/s6-rc.d/myapp/type`:

```
longrun
```

`/etc/s6-overlay/s6-rc.d/myapp/run` (chmod +x):

```sh
#!/command/with-contenv sh
exec 2>&1
exec s6-setuidgid myapp /usr/local/bin/myapp --config /etc/myapp/config.yaml
```

`/etc/s6-overlay/s6-rc.d/myapp/dependencies.d/base` — empty file.
`/etc/s6-overlay/s6-rc.d/myapp/dependencies.d/myapp-init` — empty file.

`/etc/s6-overlay/s6-rc.d/user/contents.d/myapp-init` — empty file.
`/etc/s6-overlay/s6-rc.d/user/contents.d/myapp` — empty file.

At container start, the order is: `base` services → `myapp-init` (runs the script, exits) → `myapp` (the daemon starts and stays up).

### Example 2: nginx + php-fpm with logging

```
/etc/s6-overlay/s6-rc.d/
├── nginx/
│   ├── type                       # longrun
│   ├── run                        # exec nginx -g "daemon off;"
│   ├── producer-for               # nginx-log
│   └── dependencies.d/{base,php-fpm}
├── nginx-log/
│   ├── type                       # longrun
│   ├── run                        # exec logutil-service /var/log/nginx
│   ├── consumer-for               # nginx
│   ├── pipeline-name              # nginx-pipeline
│   └── dependencies.d/{base,nginx-log-prepare}
├── nginx-log-prepare/
│   ├── type                       # oneshot
│   ├── up                         # /etc/s6-overlay/scripts/prepare-log nginx
│   └── dependencies.d/base
├── php-fpm/
│   ├── type                       # longrun
│   ├── run                        # exec php-fpm -F
│   ├── producer-for               # php-fpm-log
│   └── dependencies.d/base
├── php-fpm-log/
│   ├── type                       # longrun
│   ├── run                        # exec logutil-service /var/log/php-fpm
│   ├── consumer-for               # php-fpm
│   ├── pipeline-name              # php-fpm-pipeline
│   └── dependencies.d/{base,php-fpm-log-prepare}
├── php-fpm-log-prepare/
│   ├── type
│   ├── up
│   └── dependencies.d/base
└── user/contents.d/
    ├── nginx-pipeline
    └── php-fpm-pipeline
```

`nginx` depends on `php-fpm`, so php-fpm comes up first, then nginx; on stop, nginx goes down first, then php-fpm. Both have rotating per-service logs in `/var/log/`. With one helper script for log prep, the boilerplate is bearable.

The `prepare-log` helper (chmod +x):

```sh
#!/bin/sh -e
# /etc/s6-overlay/scripts/prepare-log
svc="$1"
mkdir -p "/var/log/$svc"
chown nobody:nogroup "/var/log/$svc"
chmod 02755 "/var/log/$svc"
```
