# The Dialect

What a `.sh` file may not use, what each baseline shell does with it, and the POSIX form that replaces it.

The observations below come from running each line under dash 0.5.12 (Debian 13) and busybox ash 1.36.1. "Accepts" means the shell ran it as Bash would. A construct either shell accepts is still out: the rule is the specification, and the other shell, or the next `/bin/sh`, is where it breaks.

## Constructs

| Bash habit                 | dash                     | busybox ash      | Write instead                                        |
| -------------------------- | ------------------------ | ---------------- | ---------------------------------------------------- |
| `local name`               | accepts                  | accepts          | `_<function>_<name>`, or a subshell body             |
| `[[ a == b ]]`             | `[[: not found`          | accepts          | `[ "${a}" = "${b}" ]`                                |
| `[ a == b ]`               | `unexpected operator`    | accepts          | `=`                                                  |
| `[[ "${v}" =~ re ]]`       | `[[: not found`          | accepts          | `case`, or `expr`, or `grep -E` on the value         |
| `[ a -a b ]`, `[ a -o b ]` | accepts                  | accepts          | `[ a ] && [ b ]`, `[ a ] \|\| [ b ]`                 |
| `function f {`             | syntax error             | accepts          | `f() {`                                              |
| `source file`              | `source: not found`      | accepts          | `. ./file`                                           |
| `arr=(a b)`                | syntax error             | syntax error     | positional parameters, or newline-separated text     |
| `${v:0:2}`                 | `Bad substitution`       | accepts          | `cut -c 1-2`, or `${v%"${v#??}"}`                    |
| `${v//a/b}`                | `Bad substitution`       | accepts          | `sed`, or a `case` and `${v%%a*}` loop               |
| `${v,,}`, `${v^^}`         | `Bad substitution`       | syntax error     | `tr '[:upper:]' '[:lower:]'`                         |
| `cmd <<<"${v}"`            | syntax error             | syntax error     | a heredoc, or `printf '%s\n' "${v}" \| cmd`          |
| `cmd <(other)`             | syntax error             | accepts          | a temp file, or a pipe into the command              |
| `cmd &>file`               | runs `cmd` in background | accepts          | `cmd >file 2>&1`                                     |
| `$'a\tb'`                  | prints `$a\tb`           | accepts          | `printf 'a\tb'`, captured if a variable is needed    |
| `{a,b}` brace expansion    | literal `{a,b}`          | literal `{a,b}`  | write the words out                                  |
| `echo "a\nb"`              | expands `\n`             | prints literally | `printf`                                             |
| `echo -n text`             | accepts                  | accepts          | `printf '%s' text`                                   |
| `read` with no variable    | `read: arg count`        | accepts          | `read -r name`                                       |
| `${RANDOM}`                | unset                    | accepts          | `awk 'BEGIN { srand(); print int(rand() * 32768) }'` |
| `${LINENO}`                | unset                    | `0` under `-c`   | do not rely on it                                    |
| `trap ... SIGINT`          | `bad trap`               | accepts          | `trap ... INT`                                       |
| `trap ... ERR`             | `bad trap`               | accepts          | explicit checks on each call                         |
| `set -o pipefail`          | version-dependent        | accepts          | check each stage separately                          |
| `export -f f`              | error                    | error            | put the function in a file the child sources         |
| `. file` with no slash     | `not found`              | `not found`      | `. ./file`                                           |

Three rows deserve a second look because they fail without an error message:

- **`&>` on dash** parses as `cmd &` followed by `>file`. The command runs in the background, its output still reaches the terminal, and the script carries on.
- **`$'...'` on dash** is a literal `$` followed by a single-quoted string, so the escape arrives unexpanded in the data.
- **`set -o pipefail`** works on dash 0.5.12 as packaged in Debian 13 and is a fatal `Illegal option` on the same upstream version in Debian 12 and Ubuntu 24.04. A construct that passes on one build of a shell is not thereby safe on that shell.

`local` and `echo -n` are accepted by both baseline shells and are still excluded: neither is in the specification, and ksh93 has no `local` at all.

## What Is in POSIX and Safe

These are specified, and behave the same on both shells:

- parameter expansions `${v:-d}`, `${v:=d}`, `${v:?msg}`, `${v:+alt}`, `${#v}`, `${v#p}`, `${v##p}`, `${v%p}`, `${v%%p}`
- `$(( ))` integer arithmetic; division by zero ends the script on both, so test the divisor first
- `$(cmd)` command substitution; a plain assignment `v=$(cmd)` carries the command's status
- `case` with glob patterns and `|` alternatives, including bracket classes such as `[![:space:]]`
- `getopts` for single-letter options
- `command -v name` to test for a command; not `which`, not `type`
- `trap` with `EXIT`, `HUP`, `INT`, `TERM`
- `return` at the top level of a sourced file, which stops the sourcing
- `printf` with `%s`, `%d`, `%b` and the usual escapes in the format string; no `%q`

## Lists Without Arrays

The positional parameters are the only list. Inside a function they belong to that function, so building one costs the caller nothing:

```sh
set --
for _collect_file in ./*.conf; do
    [ -f "${_collect_file}" ] || continue
    set -- "${@}" "${_collect_file}"
done
printf '%s files\n' "${#}"
```

The `[ -f ]` test also covers the unmatched glob, which stays as the literal `./*.conf` because there is no `nullglob`.

A list that must outlive the function, or be passed back to a caller, is newline-separated text, appended with a literal newline and read with a heredoc:

```sh
MYTOOL_FAILED="${MYTOOL_FAILED}${_apply_item}
"

while IFS= read -r _report_item; do
    [ -n "${_report_item}" ] || continue
    echo_stderr "  - ${_report_item}"
done <<EOF
${MYTOOL_FAILED}
EOF
```

This holds anything but a value containing a newline. Reject such values where they enter, with `case "${value}" in *"${NEWLINE}"*)` and `NEWLINE` set to a quoted literal newline.

There is no associative array. A lookup is a `case` statement when the keys are known, and a `grep` or `awk` over a key-value file when they are not.

## Text Without Bash Expansions

| Need                             | POSIX form                                                         |
| -------------------------------- | ------------------------------------------------------------------ |
| lower or upper case              | `printf '%s' "${v}" \| tr '[:upper:]' '[:lower:]'`                 |
| replace all                      | `printf '%s\n' "${v}" \| sed 's/find/replace/g'`                   |
| substring                        | `printf '%s' "${v}" \| cut -c 2-5`                                 |
| first character                  | `"${v%"${v#?}"}"`                                                  |
| starts with, ends with, contains | `case "${v}" in prefix*)`, `*suffix)`, `*part*)`                   |
| is an unsigned integer           | `case "${v}" in '' \| *[!0-9]*) return 1 ;; esac`                  |
| strip prefix, suffix             | `"${v#prefix}"`, `"${v%suffix}"`                                   |
| basename, dirname                | `"${v##*/}"`, `"${v%/*}"`, or the utilities when edge cases matter |
| length                           | `"${#v}"`                                                          |

A value interpolated into a `sed` expression is program text; see `references/json.md` before doing it with untrusted data.
