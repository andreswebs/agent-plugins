# Floor Helpers

Reusable predicates and text handling. These support the Floor rather than a tag: any script may need them, none is obliged to.

## Predicates

Each returns 0 or non-zero and prints nothing, so it composes into an `if !` guard. None assigns a variable, so none needs a prefix.

```sh
is_cmd_available() {
    command -v "${1}" >/dev/null 2>&1
}

is_readable_file() {
    [ -f "${1}" ] && [ -r "${1}" ]
}

is_non_empty_dir() {
    [ -d "${1}" ] && [ -r "${1}" ] && [ -n "$(ls -A "${1}" 2>/dev/null)" ]
}

is_unsigned_integer() {
    case "${1}" in
    '' | *[!0-9]*) return 1 ;;
    esac
}

is_absolute_path() {
    case "${1}" in
    /*) return 0 ;;
    esac
    return 1
}
```

`[ -f ]` and `[ -r ]` follow symlinks, so a broken symlink and a directory both fail `is_readable_file` as they should. A quoted argument is never re-parsed, so input that looks like shell or glob syntax is only ever a file name that does not exist.

`is_unsigned_integer` is the check to run before any value reaches `$(( ))` or `[ -eq ]`. Arithmetic expansion on a non-number is an error that ends the script on both shells.

## Text Handling Without Subprocesses

Trimming with parameter expansion, no `sed` or `tr` process. It takes its text from arguments or stdin, so it composes both ways:

```sh
# shellcheck disable=SC2120
text_trim() {
    if [ "${#}" -gt 0 ]; then
        _text_trim_input="${*}"
    else
        _text_trim_input=$(cat)
    fi

    _text_trim_input="${_text_trim_input#"${_text_trim_input%%[![:space:]]*}"}"
    _text_trim_input="${_text_trim_input%"${_text_trim_input##*[![:space:]]}"}"

    printf '%s' "${_text_trim_input}"
}
```

The expansions POSIX provides are `${var#prefix}` and `${var%suffix}` for stripping, their greedy forms `##` and `%%`, `${#var}` for length, and `${0##*/}` for the basename. Case folding, substitution and substrings have no expansion and take a subprocess; `references/dialect.md` lists the form for each.

## Returning a Value

Stdout is the return channel, captured with `$(...)`. Command substitution strips every trailing newline, and it runs the function in a subshell, so nothing the function assigns survives.

A function that must hand back two values, or a value and a status that are both data, sets file-level result variables named for the function and documents them:

```sh
# sets SPLIT_HOST and SPLIT_PORT
split_endpoint() {
    case "${1}" in
    *:*) ;;
    *) return 1 ;;
    esac
    SPLIT_HOST="${1%:*}"
    SPLIT_PORT="${1##*:}"
}
```

Call it directly, not inside `$(...)`, or the assignments are lost with the subshell.
