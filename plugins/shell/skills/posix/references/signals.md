# Temporary State and Signals

Two independent triggers live here. Take only the one that fired.

- **`cleanup`:** the script creates a temp file. Owes an `EXIT` trap and the three signal traps that make it fire.
- **`signals`:** the run is long enough to interrupt, or holds a resource. Owes handlers that report and exit non-zero.

## Temporary State

`mktemp` is not in POSIX. `mkdir` is, and it is atomic: it fails when the path already exists, whether as a directory, a file, or a symlink someone planted. Create one private directory and put every scratch file inside it:

```sh
MYTOOL_WORK_DIR=''

mytool_cleanup() {
    [ -z "${MYTOOL_WORK_DIR}" ] || rm -rf "${MYTOOL_WORK_DIR}"
}

mytool_make_work_dir() {
    MYTOOL_WORK_DIR="${TMPDIR:-/tmp}/mytool.${$}"
    if ! mkdir -m 700 "${MYTOOL_WORK_DIR}"; then
        echo_stderr "failed to create ${MYTOOL_WORK_DIR}"
        MYTOOL_WORK_DIR=''
        return 1
    fi
}

trap mytool_cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
mytool_make_work_dir || exit 1
```

The name is predictable, so what protects it is the failing `mkdir`, never a prior existence test: `[ -e ]` followed by a create is a race. On failure the variable is cleared, so the trap cannot remove a directory this run does not own. `-m 700` sets the mode at creation, with no window in which the directory is readable by others.

The traps are registered before the directory is created so no path can skip them, and the handler tolerates the empty variable.

### Why the Signal Traps

On dash and busybox ash an `EXIT` trap does not fire when the shell dies of an untrapped signal. A script with only `trap mytool_cleanup EXIT` leaves its directory behind on Ctrl-C. Trapping the signal and calling `exit` turns the death into an ordinary exit, which does run the `EXIT` trap. This differs from Bash, where the `EXIT` trap alone is enough, and it is why `cleanup` owes all four lines.

`KILL` cannot be trapped. Nothing runs, and the directory stays.

Signal names carry no `SIG` prefix: dash rejects `trap ... SIGINT` as a bad trap.

Scratch needed per iteration of a loop is one file created before the loop and truncated inside it with `: >"${file}"`, not one file per iteration.

## Signal Handlers

A long-running script replaces the three bare `exit` traps with a handler that says how far the run got:

```sh
MYTOOL_APPLIED_COUNT=0
MYTOOL_TOTAL_COUNT=0

mytool_shutdown() {
    echo_stderr "received ${1} after ${MYTOOL_APPLIED_COUNT} of ${MYTOOL_TOTAL_COUNT} changes applied"

    case "${1}" in
    HUP) exit 129 ;;
    INT) exit 130 ;;
    TERM) exit 143 ;;
    *) exit 1 ;;
    esac
}

trap mytool_cleanup EXIT
trap 'mytool_shutdown HUP' HUP
trap 'mytool_shutdown INT' INT
trap 'mytool_shutdown TERM' TERM
```

The handler exits 128 plus the signal number, which is what a shell reports for an uncaught signal. `exit 0` here is only correct for a daemon whose whole job was to keep running; anything that mutates state must not report success for a half-applied run.

The counters are file-level variables because the handler runs in the main shell and can only see what is global. That is the `partial-run` pattern in `references/cli.md`: a script that loops over a work list and can be interrupted needs both tags.

A trap runs only after the foreground command returns. A script blocked in a long `sleep` or a slow child does not react until that command ends. To stay responsive, run the child in the background and `wait` for it, since `wait` is interrupted by a trapped signal:

```sh
slow_command &
MYTOOL_CHILD_PID="${!}"
wait "${MYTOOL_CHILD_PID}"
```

The handler then owes a `kill "${MYTOOL_CHILD_PID}" 2>/dev/null` before it exits, or the child outlives the script.
