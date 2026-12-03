---
name: posix
description: >
  POSIX sh conventions and defensive patterns for writing, reviewing, and
  modifying portable shell scripts, with dash and busybox ash as the baseline
  and a verify script that runs each file under both. Use only when the user
  explicitly asks for a POSIX or sh script, names dash or busybox ash as the
  target, the file being changed has a `#!/bin/sh` or `#!/usr/bin/env sh`
  shebang, or the target is known to have no Bash, such as a busybox-only
  image, an initramfs, or an installer piped to sh. A `.sh` extension, or a
  container context where the absence of Bash is only assumed, is not a
  request.
compatibility: >
  Requires shellcheck and shfmt. Runtime verification needs docker or podman
  to run dash and busybox ash in containers; without one the verify script
  falls back to lint and syntax checks and reports the files as unverified.
---

# POSIX Shell Scripting

POSIX is a specification, not a shell. The script runs on dash, busybox ash, or whatever `/bin/sh` is on the machine, and each implements the specification with its own gaps and extensions. Portable therefore means run on the shells it will meet. The baseline here is dash and busybox ash, and a script is done when it is verified: `scripts/verify.sh` has run it under both.

## When This Applies

Follow this skill in exactly three cases:

- the user asked, in their own words, for a POSIX or sh script, or named dash or busybox ash as the target
- the file being changed already starts with `#!/bin/sh` or `#!/usr/bin/env sh`
- the target is known to have no Bash: the user said so, or the task shows it, as with a busybox-only image, an initramfs, or an installer piped to sh

A `.sh` extension, a container, or a guess that Bash might be missing is not a request. Where the absence of Bash is plausible but not established, ask or check before choosing. If no case holds, stop here, say in one line that the script was not requested as POSIX sh, and write it as the task otherwise calls for.

Most scripts need the Floor and nothing else. Everything beyond it is gated: each feature has exactly one trigger, and a feature whose trigger has not fired is a defect, not a nicety.

Work in this order: triage, write to the Floor, load only the references whose tags fired, verify.

## Triage

Walk this column before writing and name the tags that fire. Each trigger is an observable fact about what the script does, not a judgement about how important it is.

| If the script...                                        | Tag           | Pattern                   |
| ------------------------------------------------------- | ------------- | ------------------------- |
| takes options                                           | `cli`         | `references/cli.md`       |
| mutates state outside its own output                    | `dry-run`     | `references/cli.md`       |
| loops over a work list                                  | `partial-run` | `references/cli.md`       |
| creates a temp file                                     | `cleanup`     | `references/signals.md`   |
| can be interrupted mid-run                              | `signals`     | `references/signals.md`   |
| calls a command POSIX does not specify                  | `deps`        | `references/utilities.md` |
| builds a jq, awk, sed or sql program from a shell value | `json`        | `references/json.md`      |
| has more than a handful of functions, or will be tailed | `logger`      | `references/logging.md`   |
| has a path a caller or test must redirect               | `config`      | `references/config.md`    |
| is sourced by other code                                | `library`     | `references/library.md`   |
| holds logic worth isolating from its side effects       | `tests`       | `references/testing.md`   |

State the result in one line before writing, absences included:

```text
Floor + cleanup + partial-run. No cli, no deps, no logger, no config, no library, no tests.
```

Naming the absences makes the decision auditable: the missing machinery was considered and declined, not forgotten.

Line count, anticipated growth, symmetry with a sibling script, and the script feeling important are not triggers. A linear script that takes no arguments and mutates nothing needs no tags at all.

Re-run triage on each change, only for the triggers that change could have crossed. Tags accumulate, they do not escalate: firing `dry-run` does not pull in `logger`.

## The Floor

What every script owes, whatever its tags:

- the `.sh` extension and the `#!/bin/sh` shebang
- strict mode, without `pipefail`
- only shell constructs and utility options that POSIX.1-2018 specifies
- a `main` function behind the guard variable, once the file defines any function
- braced, quoted expansions
- `printf` for output, never `echo`
- function variables prefixed with the function's name
- clean `shellcheck` and `shfmt`
- explicit checks on fallible calls
- diagnostics on stderr
- comments only where they explain why
- verified under dash and busybox ash

### Script Files

```sh
#!/bin/sh

set -o errexit
set -o nounset
```

`set -o pipefail` stays out. It entered POSIX in 2024 and dash 0.5.12 as shipped in Debian 12 and Ubuntu 24.04 rejects it as an illegal option, which ends the script on its second line. A pipeline therefore reports only its last command's status: where an earlier stage can fail, capture its output in a variable or a file first and check that step on its own.

A file that is sourced rather than executed sets no strict mode; that is the `library` tag.

New scripts get `#!/bin/sh`. A shebang is an absolute path, so it is a claim about the target's filesystem, and not every target keeps it. Termux on Android has neither `/bin/sh` nor `/usr/bin/env` at those paths: standard shebangs run there only through its `termux-exec` package, or after `termux-fix-shebang` rewrites them, and `/tmp` does not exist. The Nix build sandbox has `/bin/sh` and no `/usr/bin/env`. No shebang survives every layout, so the guard is to depend on it as little as possible:

- name commands and let `PATH` find them; no `/bin/`, `/usr/bin/` or other absolute command path in the body
- put scratch files under `${TMPDIR:-/tmp}`, never a literal `/tmp`
- run a sibling script as `sh "${SCRIPT_DIR}/other.sh"`, which ignores its shebang
- when the target is Termux, or its layout is unknown, give the invocation as `sh ./mytool.sh` in usage text and instructions

Keep `#!/usr/bin/env sh` where an existing file already has it.

### The Dialect

Write what POSIX.1-2018 specifies and nothing a particular shell adds. The constructs most often carried over from Bash, none of which belong in a `.sh` file:

- `local`, `declare`, `typeset`
- `[[ ]]`, `==` inside `[ ]`, `=~`
- arrays, `${var:0:1}`, `${var//a/b}`, `${var,,}`
- `<<<`, `<(...)`, `&>`, `{a,b}`, `$'...'`
- the `function` keyword, `source`, `echo -n`, `echo -e`
- `SIG`-prefixed trap names, `ERR` and `RETURN` traps, `$RANDOM`, `$BASH_SOURCE`, `$FUNCNAME`, `$PIPESTATUS`

busybox ash accepts many of these, so a script that passes there can still die on dash. Before writing any construct learned from Bash, look it up in `references/dialect.md`, which gives the observed behaviour on both shells and the POSIX form that replaces it.

The same rule holds for utilities: POSIX-specified commands with POSIX-specified options, so short flags, and no `mktemp`, `realpath`, `readlink`, `seq`, `sed -i` or `grep -o`. `references/utilities.md` carries the replacement for each.

### Main Guard

A script that defines any function puts its top-level flow in `main` and ends with the guarded call:

```sh
[ -n "${MYTOOL_SOURCED:-}" ] || main "${@}"
```

POSIX sh cannot tell that it is being sourced, so the file is told: a test sets `MYTOOL_SOURCED=1` before sourcing it and gets the functions without the run. Name the variable with the project's prefix. Unset, the file runs normally, including when piped to `sh -s`.

A linear script with no functions owes no `main`.

### Formatting and Linting

Follow `.editorconfig` when present, otherwise 4 spaces. `scripts/verify.sh` runs both tools; to run them alone:

```sh
shellcheck --shell=sh --external-sources ./*.sh
shfmt --language-dialect posix --indent 4 --write ./*.sh
```

Silence a shellcheck finding with a targeted `# shellcheck disable=SCxxxx` on the line directly above it, only when the finding is a false positive.

### Syntax Conventions

Define functions as `name() {`, with nothing before the name:

```sh
do_thing() {
```

Use `[ ]` with `=` for strings and `-eq`, `-lt` and friends for integers. Join conditions with `&&` and `||` between separate brackets, never `-a` and `-o` inside one. Match patterns with `case`, which is the POSIX answer to both `[[ == ]]` globs and most `=~` uses:

```sh
case "${name}" in
prefix*) handle_prefixed ;;
'' | *[!0-9]*) return 1 ;;
esac
```

Arithmetic is `$((count + 1))`, with integers only.

### Variables

Always brace and quote: `"${EXAMPLE}"`, never `$EXAMPLE`, `${EXAMPLE}` or `"$EXAMPLE"`. That includes the specials: `"${1}"`, `"${@}"`, `"${#}"`, `"${?}"`.

Without `local`, every assignment in a function is global. Name a function's variables `_<function>_<name>`, so a collision shows up in `grep`:

```sh
text_lower() {
    _text_lower_input="${1}"
    printf '%s' "${_text_lower_input}" | tr '[:upper:]' '[:lower:]'
}
```

A function that recurses, or that must not leak any state, takes a subshell body instead. Its assignments, `cd` and `exit` then end with it, at the cost of a fork, and it can no longer set anything for its caller:

```sh
count_entries() (
    cd "${1}" || exit 1
    set -- *
    printf '%s\n' "${#}"
)
```

File-level names are upper case with the project's prefix. Use `readonly` for constants.

Assign, then export or mark read-only, whenever the value comes from a command. `export name=$(cmd)` and `readonly name=$(cmd)` are masking: the status belongs to `export`, which always succeeds. A plain `name=$(cmd)` carries the command's status.

The only list is the positional parameters. `set -- a b c` builds one, `set -- "${@}" d` appends, `for item in "${@}"` walks it, and a function receives its own. `references/dialect.md` covers lists that outlive a function.

Heredocs: `<<'EOF'` expands nothing, `<<EOF` expands everything. Quote the delimiter for usage text and embedded programs.

### Output

`echo` is the documented disagreement: given `echo "C:\new"`, dash prints two lines and busybox ash prints one, and POSIX leaves both legal. Use `printf` with a format string, and keep data out of the format:

```sh
printf '%s\n' "${message}"
```

### Error Handling

`errexit` is advisory, not a safety net. It does not fire inside command substitutions used as arguments, test conditions, or `&&` and `||` chains, nor in functions called from those positions. Check every fallible call explicitly:

```sh
if ! _load_config_text=$(cat "${config_file}"); then
    echo_stderr "failed to read ${config_file}"
    return 1
fi
```

- Return 0 for success and non-zero for failure. Reserve distinct non-zero codes for failures a caller must tell apart.
- Always fail with the reason on stderr, never with a bare non-zero exit.
- When the user can fix several problems in one pass, collect them all before failing.

The whole stderr requirement at the Floor is one function:

```sh
echo_stderr() {
    printf '%s\n' "${*}" >&2
}
```

### Functions

- Standard output is reserved for a function's return value. Diagnostics, progress, and errors go to stderr.
- Name predicates `is_*`. They print nothing and communicate only through exit status.
- Validate arguments at the top of the function.

`references/helpers.md` carries reusable predicates and text handling.

### Reading Input

Always read with `IFS= read -r`, into a named variable:

```sh
while IFS= read -r line; do
    process "${line}"
done <"${file}"
```

Iterate over a multi-line value with a heredoc, not a pipe. A pipe puts the loop in a subshell, so any variable it sets is lost when the loop ends:

```sh
while IFS= read -r item; do
    [ -n "${item}" ] || continue
    process "${item}"
done <<EOF
${items}
EOF
```

### Paths

Resolve a path before trusting it. Without `realpath`, the directory is resolved by entering it and the name is appended:

```sh
path_resolve() {
    _path_resolve_dir=$(CDPATH='' cd -- "$(dirname -- "${1}")" 2>/dev/null && pwd -P) || return 1
    printf '%s/%s\n' "${_path_resolve_dir%/}" "$(basename -- "${1}")"
}
```

`CDPATH=''` stops `cd` from searching elsewhere and printing the directory it picked. `pwd -P` collapses `..` and symlinks in the directory part; a symlink in the final component is left for `[ -f ]` and `[ -r ]`, which follow it and fail on a broken one.

A script that needs its own directory:

```sh
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "${0}")" && pwd -P)
```

This holds for an executed file only. A sourced file sees the caller's `${0}`; that is the `library` tag.

The `.` command searches `PATH` for a name without a slash, and both baseline shells fail on `. lib.sh` even when it sits in the working directory. Always source by a path containing a slash: `. ./lib.sh` or `. "${SCRIPT_DIR}/lib.sh"`.

## Verify

From the project root, pass every file written or changed:

```sh
sh "${SKILL_DIR}/scripts/verify.sh" mytool.sh test/mytool_test.sh
```

`SKILL_DIR` is this skill's directory. The script lints each file on the host, syntax-checks it under dash and busybox ash in containers, and executes every `*_test.sh` file under both. Add `-r 'COMMAND'` to run a command under each shell and compare stdout and exit status; use it for a script with no tests, on a read-only invocation such as `-r './mytool.sh --help'` or a failure path such as `-r './mytool.sh --bogus'`. The project root is mounted read-only and the network is off, so the command cannot change the host.

Each check prints `STATUS`, `TARGET`, `CHECK` and subject on one tab-separated line, and failed output goes to stderr. Act on the exit status:

| Exit | Meaning                                                  | Do                                                                                       |
| ---- | -------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| 0    | every check passed, including the runs under both shells | report the script as verified on dash and busybox ash                                    |
| 1    | a check failed                                           | fix and re-run                                                                           |
| 2    | usage error, or `shellcheck` or `shfmt` missing          | fix the invocation or ask the user to install the tool                                   |
| 3    | lint passed, but a shell could not be run in a container | report the script as linted and unverified, naming each `SKIP` line; do not say portable |

Done when the script exits 0, or exits 3 and the reply says which shells went unverified.

Verified means dash and busybox ash, nothing wider. A target whose `sh` is another shell, such as Bash in sh mode on macOS and NixOS or the system shell on Android, is outside what the script ran: say so when the user names such a target.

The dash image defaults to current Debian stable. When the script must also run on older systems, repeat the run with `POSIX_VERIFY_DASH_IMAGE=ubuntu:24.04`, or the image the target actually uses.

## Reviewing Existing Scripts

Run `scripts/verify.sh` first. It catches items 1 and 2 mechanically, and most of item 3 on dash. The rest need reading.

Always, regardless of tags:

1. a construct outside POSIX.1-2018, including ones busybox ash tolerates
2. unquoted or unbraced expansions
3. `echo` printing anything but a fixed, backslash-free literal
4. a non-POSIX utility or option with no entry in the script's dependency check
5. `errexit` relied on inside functions, conditions, or command substitutions, or a pipeline whose earlier stages are assumed checked
6. `export x=$(cmd)` or `readonly x=$(cmd)` masking exit status
7. a function variable without its function's prefix
8. `.` given a name without a slash
9. an absolute path to a command, a literal `/tmp`, or a sibling script executed through its shebang
10. paths used without resolution
11. diagnostics or logs on stdout
12. a script that defines functions and runs its flow outside `main`, or calls `main` without the guard variable

Then triage the script as written and check only what its tags owe:

| Tag           | Check                                                                      |
| ------------- | -------------------------------------------------------------------------- |
| `json`        | shell values interpolated into jq, awk or other embedded programs          |
| `deps`        | a non-POSIX command or option used before it is probed                     |
| `cleanup`     | temp state with no `EXIT` trap, or an `EXIT` trap with no signal traps     |
| `signals`     | a signal handler that exits 0                                              |
| `dry-run`     | mutation reachable without an explicit `--apply`                           |
| `partial-run` | a loop that reports success without saying how far it got                  |
| `cli`         | an unrecognised option ignored rather than failing                         |
| `library`     | strict mode set, or work done, when the file is sourced                    |
| `tests`       | no failure-path or adversarial tests, or tests never run under both shells |

Finally, the reverse check: machinery present whose trigger never fired. A leveled logger, reload handler, dry-run flag, or config indirection in a script that is linear, takes no arguments, and mutates nothing is a finding in its own right. Report it as one.
