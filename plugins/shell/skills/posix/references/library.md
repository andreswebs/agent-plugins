# Sourced Libraries

**Trigger:** the file is sourced by other code.

A library owes five things beyond the Floor:

- **No strict mode.** It runs in the caller's shell, and flipping options underneath a caller changes behaviour the caller did not ask for.
- **Explicit checks instead.** Since `errexit` may not be set at all, every fallible call is checked, as under Error Handling in the Floor.
- **No work at load time.** Definitions and constant assignments only. A library that acts when sourced cannot be loaded by a test.
- **No shebang and no execute bit.** POSIX sh gives a file no way to detect that it was executed rather than sourced, so the file says what it is by how it is installed. Its first line is a comment naming it as a library to be sourced.
- **A prefix on everything.** Every function and every variable shares the caller's single namespace, including the `_<function>_<name>` variables, so the function names themselves carry the library's prefix: `mylib_trim`, and inside it `_mylib_trim_input`.

```sh
# mylib.sh - text helpers. Source this file; do not execute it.

mylib_trim() {
    _mylib_trim_input="${1}"
    _mylib_trim_input="${_mylib_trim_input#"${_mylib_trim_input%%[![:space:]]*}"}"
    _mylib_trim_input="${_mylib_trim_input%"${_mylib_trim_input##*[![:space:]]}"}"
    printf '%s' "${_mylib_trim_input}"
}
```

## Sourcing It

The `.` command searches `PATH` when the name has no slash, and does not look in the working directory. The caller resolves its own location and sources by full path:

```sh
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "${0}")" && pwd -P)

if [ ! -r "${SCRIPT_DIR}/mylib.sh" ]; then
    echo_stderr "missing library: ${SCRIPT_DIR}/mylib.sh"
    exit 1
fi
. "${SCRIPT_DIR}/mylib.sh"
```

Test for the file first. A `.` that cannot find its file ends a non-interactive shell on the spot, with the shell's own message and no chance to add context.

Shellcheck cannot follow a computed path. Tell it where the file is with a directive on the line above the `.`:

```sh
# shellcheck source=./mylib.sh
. "${SCRIPT_DIR}/mylib.sh"
```

## What a Library Cannot Know

A sourced file sees the caller's `${0}`, the caller's positional parameters unless the shell was given others, and the caller's options. It has no `BASH_SOURCE` to find itself with. A library that needs a sibling file takes the directory from its caller, as an argument to an init function or a variable the caller sets before sourcing:

```sh
mylib_init() {
    MYLIB_DATA_DIR="${1}"
    [ -d "${MYLIB_DATA_DIR}" ]
}
```

`return` at the top level of a sourced file stops the sourcing and is specified by POSIX. It suits a guard against double loading:

```sh
[ -z "${MYLIB_LOADED:-}" ] || return 0
MYLIB_LOADED=1
```

## Executable Files Tests Source

An executable script is also sourced, by its own tests. That is the Floor's guard variable and not this tag: the file keeps its shebang and strict mode, and the test restores what it needs after sourcing. `references/testing.md` has the pattern.
