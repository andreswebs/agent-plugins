# CLI Structure, Dry Runs, Partial Runs

Three independent triggers live here. Take only the ones that fired.

- **`cli`:** the script takes options. Owes `usage`, a parsing loop, and a `main` that dispatches.
- **`dry-run`:** the script mutates state outside its own output. Owes a dry-run default and an `--apply` flag.
- **`partial-run`:** the script loops over a work list. Owes per-item accounting.

A script taking one positional argument fires none of these: it validates the argument and moves on.

## Argument Parsing

`usage` describes the interface, `mytool_parse_arguments` resolves an action, `main` dispatches it. Nothing does real work while parsing.

```sh
MYTOOL_ACTION=''

usage() {
    cat >&2 <<'EOF'
mytool - one-line description

Usage:
  mytool
  mytool init-config [--overwrite | -w]
  mytool --help | -h
  mytool --version | -v

Commands:
  init-config
    Initialize configuration files

Options:
  --help, -h
    Show this help

  --version, -v
    Show version information

  --overwrite, -w
    Overwrite existing configuration files (use with init-config)
EOF
}

mytool_parse_arguments() {
    MYTOOL_ACTION='root'

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --version | -v)
            mytool_version >&2
            exit 0
            ;;
        --help | -h)
            usage
            exit 0
            ;;
        init-config)
            MYTOOL_ACTION='init-config'
            shift
            break
            ;;
        *) break ;;
        esac
    done

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --overwrite | -w)
            if [ "${MYTOOL_ACTION}" = 'init-config' ]; then
                MYTOOL_ACTION='init-config-overwrite'
            fi
            shift
            ;;
        -?*)
            echo_stderr "${0##*/}: invalid option: ${1}"
            exit 1
            ;;
        *)
            echo_stderr "${0##*/}: invalid argument: ${1}"
            exit 1
            ;;
        esac
    done
}

main() {
    mytool_parse_arguments "${@}"
    case "${MYTOOL_ACTION}" in
    init-config) mytool_config_init ;;
    init-config-overwrite) mytool_config_init overwrite ;;
    root) mytool_main ;;
    esac
}

[ -n "${MYTOOL_SOURCED:-}" ] || main "${@}"
```

### Notes

**Two passes, not one.** The first loop resolves the command, the second its options. This keeps `--overwrite` from being accepted before the command it modifies.

**`-?*` before `*`.** The `-?*` arm catches anything that looks like an unknown option and fails; without it, a mistyped `--overwirte` falls through to `*`. An unrecognised option always exits non-zero.

**The result is a file-level variable.** A function cannot hand its caller a changed argument list, and there is no `local` for the caller to declare a slot with. The parser therefore writes `MYTOOL_ACTION`, declared at file level, and `main` reads it. A script whose options leave operands behind parses inside `main` instead, where `shift` consumes `main`'s own parameters and what remains is the operand list.

**`usage` and `--version` write to stderr.** Stdout stays reserved for whatever the tool actually produces. Both still exit 0, since asking for help is not an error.

**Long options are parsed by hand.** `getopts` is in POSIX and handles single-letter options, including clustering such as `-ab`. Use it when the interface is short options only; it has no long-option form.

**An option that takes a value** checks that the value exists before reading it:

```sh
--output | -o)
    if [ "${#}" -lt 2 ]; then
        echo_stderr "${0##*/}: ${1} needs a value"
        exit 1
    fi
    MYTOOL_OUTPUT="${2}"
    shift 2
    ;;
```

Without the check, `"${2}"` under `nounset` ends the script with the shell's message instead of the tool's.

## Dry Run

A script that mutates anything outside its own output defaults to a dry run, with applying gated behind an explicit `--apply`:

```sh
MYTOOL_APPLY='false'

case "${1}" in
--apply) MYTOOL_APPLY='true' ;;
esac
```

The default protects the expensive mistake and the flag is the record that someone chose it.

A dry run enumerates and counts what it would change, item by item, rather than announcing intent:

```sh
if [ "${MYTOOL_APPLY}" != 'true' ]; then
    echo_stderr "would delete ${_mytool_apply_all_item}"
    continue
fi
```

Enumerating from the same loop that applies is what keeps the two in agreement. A dry run computed by a separate code path drifts from the real one.

## Partial-Run Reporting

A loop over a work list reports how far it got, because "failed" and "failed after changing 40 of 60 things" call for different responses. A read-only probe owes the same accounting.

The work list arrives as the function's positional parameters, and the failures accumulate as newline-separated text:

```sh
mytool_apply_all() {
    _mytool_apply_all_total="${#}"
    _mytool_apply_all_applied=0
    _mytool_apply_all_failed=''

    for _mytool_apply_all_item in "${@}"; do
        if ! mytool_apply_change "${_mytool_apply_all_item}"; then
            _mytool_apply_all_failed="${_mytool_apply_all_failed}  - ${_mytool_apply_all_item}
"
            continue
        fi
        _mytool_apply_all_applied=$((_mytool_apply_all_applied + 1))
    done

    echo_stderr "applied ${_mytool_apply_all_applied} of ${_mytool_apply_all_total}"

    if [ -n "${_mytool_apply_all_failed}" ]; then
        echo_stderr "failed:"
        printf '%s' "${_mytool_apply_all_failed}" >&2
        return 1
    fi
}
```

Three obligations:

- **Continue or abort is a deliberate choice.** `continue` suits independent items; a dependent sequence breaks out on the first failure. Either way the count is reported.
- **Name the failures, not just the number.**
- **Exit non-zero if any item failed.**

A work list read from a file or a command uses the `while IFS= read -r` loop over a heredoc or a redirect, never a pipe: the counters would be set in a subshell and read back as zero.

A script with both this tag and `signals` keeps the counters in file-level variables, where the handler can report them. See `references/signals.md`.
