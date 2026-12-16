#!/usr/bin/env bash

# Sourced by every probe and by hunt. No strict mode: the caller owns that,
# and a library that sets it changes the behaviour of code it cannot see.

if [ -n "${FIND_NEEDLE_LIB_SOURCED:-}" ]; then
    return 0
fi
FIND_NEEDLE_LIB_SOURCED="true"

# The exit codes are the probe contract. 1 and 2 carry the whole design: a
# surface that was searched and held nothing is evidence, a surface that could
# not be reached is not.
readonly FN_EXIT_HITS=0
readonly FN_EXIT_NOTHING=1
readonly FN_EXIT_UNREACHABLE=2
readonly FN_EXIT_USAGE=64
readonly FN_EXIT_INTERNAL=70

FN_PROBE="unknown"
FN_SURFACE="unknown"
FN_FORMAT=""
FN_TEXT_RENDERER=""

# A hit inside a dependency tree, a language cache or an editor's local history
# is a copy of something that also exists in a project, so it can never be the
# needle, only a duplicate of it. Pruning them is what makes a name search
# usable over a whole home directory rather than over one repository.
#
# A bare name matches at any depth; a pattern containing a slash is anchored,
# which is the only way to prune 'Library/Caches' without also pruning every
# directory a project happens to call 'Caches'.
# shellcheck disable=SC2034 # consumed by the probes that source this file
PRUNE_DIRS=(
    ".git" "node_modules" "node-modules" ".venv" "vendor" ".terraform"
    ".pub-cache" ".rbenv" ".cargo" ".deno" ".bun" ".gradle" ".cocoapods"
    ".nix-profile" ".cache" ".cursor" "fvm" "site-packages" "ebin"
    "**/go/pkg/mod"
    "**/Library/Caches"
    # Editor-managed trees hold vendored third-party code, and the needle is
    # always something the user wrote.
    "**/.vscode/extensions"
    "**/.vscode-oss/extensions"
    "**/.burrito"
    # Editor local history stores timestamped copies under opaque basenames,
    # so it multiplies every genuine hit. It is a recovery surface rather than
    # a haystack; see the skill's references/recovery.md.
    "**/Code/User/History"
    "**/.history"
)

function echo_stderr() {
    echo "${*}" >&2
}

function is_cmd_available() {
    command -v "${1}" >/dev/null 2>&1
}

function is_positive_integer() {
    [[ "${1}" =~ ^[0-9]+$ ]]
}

function is_readable_file() {
    [ -f "${1}" ] && [ -r "${1}" ]
}

function fn_exit_codes() {
    echo "hits=${FN_EXIT_HITS}"
    echo "nothing=${FN_EXIT_NOTHING}"
    echo "unreachable=${FN_EXIT_UNREACHABLE}"
    echo "usage=${FN_EXIT_USAGE}"
    echo "internal=${FN_EXIT_INTERNAL}"
}

function fn_is_under_hunt() {
    [ -n "${FIND_NEEDLE_HUNT:-}" ]
}

# Resolved from BASH_SOURCE rather than from the working directory, because a
# probe is run from wherever the searcher happens to stand.
function fn_scripts_dir() {
    local dir
    if ! dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd); then
        echo_stderr "${FN_PROBE}: cannot resolve the scripts directory"
        return 1
    fi
    echo "${dir}"
}

function fn_jq_lib_dir() {
    local scripts
    if ! scripts=$(fn_scripts_dir); then
        return 1
    fi
    echo "${scripts}/jq"
}

# Every missing dependency is reported at once: the searcher fixes their
# environment in one pass rather than discovering the next gap on the next run.
function fn_preflight() {
    local problems=()
    local cmd

    for cmd in "${@}"; do
        if ! is_cmd_available "${cmd}"; then
            problems+=("missing command: ${cmd}")
        fi
    done

    if ! is_cmd_available jq; then
        problems+=("missing command: jq (1.7 or newer)")
    else
        local jq_version jq_major jq_minor
        jq_version=$(jq --version 2>/dev/null) || jq_version=""
        jq_version="${jq_version#jq-}"
        jq_major="${jq_version%%.*}"
        jq_minor="${jq_version#*.}"
        jq_minor="${jq_minor%%.*}"
        if is_positive_integer "${jq_major}" && is_positive_integer "${jq_minor}"; then
            # --raw-output0 arrived in 1.7 and is how paths cross a pipe safely
            if [ "${jq_major}" -lt 1 ] || { [ "${jq_major}" -eq 1 ] && [ "${jq_minor}" -lt 7 ]; }; then
                problems+=("jq 1.7 or newer required, found ${jq_version}")
            fi
        else
            problems+=("cannot read the jq version, found '${jq_version}'")
        fi
    fi

    # Associative arrays carry the per-file scores, and expanding an empty
    # array under nounset is only safe from 4.4. macOS ships 3.2 as /bin/bash.
    if [ "${BASH_VERSINFO[0]}" -lt 4 ] ||
        { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
        problems+=("bash 4.4 or newer required, running ${BASH_VERSION}")
    fi

    if [ "${#problems[@]}" -gt 0 ]; then
        local problem
        echo_stderr "${FN_PROBE}: cannot run:"
        for problem in "${problems[@]}"; do
            echo_stderr "${FN_PROBE}:   ${problem}"
        done
        return 1
    fi
}

function fn_timestamp() {
    # No GNU-only flag: -u and this format string are POSIX, and probes must
    # run on a machine that has only BSD date.
    date -u +%Y-%m-%dT%H:%M:%SZ
}

# GNU stat and BSD stat agree on the numbers and disagree on every flag, so
# the dialect is detected once and the field list spelled twice. Shared here
# rather than in the probe because probe-git and probe-witness need it too.
function fn_stat_dialect() {
    if stat --version >/dev/null 2>&1; then
        echo "gnu"
        return 0
    fi
    if stat -f '%i' -- . >/dev/null 2>&1; then
        echo "bsd"
        return 0
    fi

    return 1
}

# Prints one TSV line: inode, link count, size, mtime as an epoch, and the
# file kind as one of file, dir, symlink or other. Returns 1 when the path
# cannot be read and 2 when neither stat dialect works.
function fn_stat_fields() {
    local -r path="${1}"

    local dialect
    if ! dialect=$(fn_stat_dialect); then
        return 2
    fi

    local packed
    if [ "${dialect}" = "gnu" ]; then
        packed=$(stat -c '%i|%h|%s|%Y|%F' -- "${path}" 2>/dev/null) || return 1
    else
        # neither dialect follows a symlink without -L, which is what makes a
        # dangling link reportable rather than an error
        packed=$(stat -f '%i|%l|%z|%m|%HT' -- "${path}" 2>/dev/null) || return 1
    fi

    local -r described="${packed##*|}"
    local kind
    case "${described,,}" in
    "regular file" | "regular empty file")
        kind="file"
        ;;
    "directory")
        kind="dir"
        ;;
    "symbolic link")
        kind="symlink"
        ;;
    *)
        kind="other"
        ;;
    esac

    local -r numbers="${packed%|*}"
    printf '%s\t%s\n' "${numbers//|/$'\t'}" "${kind}"
}

function fn_set_identity() {
    FN_PROBE="${1}"
    FN_SURFACE="${2}"
}

function fn_set_format() {
    local -r requested="${1}"

    case "${requested}" in
    jsonl | text)
        FN_FORMAT="${requested}"
        ;;
    *)
        echo_stderr "${FN_PROBE}: --format must be jsonl or text, got '${requested}'"
        return 1
        ;;
    esac
}

# A probe that has a table worth printing names the jq program that draws it;
# without one, the generic key=value text buffer is used.
function fn_set_text_renderer() {
    FN_TEXT_RENDERER="${1}"
}

# Runs a shipped jq program by name, with the library path resolved from this
# file so that `include "lib";` works from any working directory.
function fn_jq_run() {
    local -r name="${1}"
    shift

    local lib
    if ! lib=$(fn_jq_lib_dir); then
        return 1
    fi

    jq --library-path "${lib}" --from-file "${lib}/${name}.jq" "${@}"
}

function fn_format() {
    if [ -n "${FN_FORMAT}" ]; then
        echo "${FN_FORMAT}"
    elif fn_is_under_hunt; then
        echo "jsonl"
    else
        echo "text"
    fi
}

# Records are buffered rather than streamed so that the text renderer sees the
# whole run, and so that the mandatory haystack record can be emitted by the
# probe at the point it knows the answer without dictating output order.
FN_RECORDS_FILE=""
FN_TEXT_FILE=""

function fn_open_records() {
    local dir
    if ! dir=$(mktemp -d "${TMPDIR:-/tmp}/find-needle.XXXXXX"); then
        echo_stderr "${FN_PROBE}: cannot create a scratch directory"
        return 1
    fi
    FN_RECORDS_FILE="${dir}/records.jsonl"
    FN_TEXT_FILE="${dir}/records.txt"
    : >"${FN_RECORDS_FILE}"
    : >"${FN_TEXT_FILE}"
}

function fn_close_records() {
    if [ -n "${FN_RECORDS_FILE}" ]; then
        rm -rf "$(dirname "${FN_RECORDS_FILE}")"
        FN_RECORDS_FILE=""
        FN_TEXT_FILE=""
    fi
}

# The one jq permitted outside scripts/jq: a single line that packs named
# arguments into an object and nothing else. Every value reaches jq through
# --arg or --argjson, so a needle containing a quote or a backslash survives
# byte-exact and no value is ever interpolated into the program text.
function fn_build_object() {
    local args=()
    local item key value

    for item in "${@}"; do
        if [[ "${item}" == *":="* ]]; then
            key="${item%%:=*}"
            value="${item#*:=}"
            args+=(--argjson "${key}" "${value}")
        elif [[ "${item}" == *"="* ]]; then
            key="${item%%=*}"
            value="${item#*=}"
            args+=(--arg "${key}" "${value}")
        else
            echo_stderr "${FN_PROBE}: record field '${item}' is not KEY=VALUE or KEY:=JSON"
            return 1
        fi
    done

    jq --null-input --compact-output "${args[@]}" '$ARGS.named'
}

function fn_text_line() {
    local -r label="${1}"
    shift

    local text_parts=()
    local item
    for item in "${@}"; do
        text_parts+=("${item/:=/=}")
    done

    printf '%-13s %s\n' "${label}" "${text_parts[*]}" >>"${FN_TEXT_FILE}"
}

# Every directory below the root that holds a .git entry, the root itself
# excepted. A repository cloned into the tree is vendored: the needle is
# something the user wrote, and in a consulting tree the clones are most of
# the noise a name or content pass returns. --prune keeps fd out of each
# .git it finds, since nothing inside one is a repository root.
function fn_nested_repo_roots() {
    local -r root="${1}"
    local marker repo

    while IFS= read -r marker; do
        [ -n "${marker}" ] || continue
        repo="${marker%/}"
        repo="${repo%/.git}"
        [ "${repo}" != "${root}" ] || continue
        printf '%s\n' "${repo}"
    done < <(fd --hidden --no-ignore --absolute-path --prune --glob '.git' "${root}" 2>/dev/null || true)
}

function fn_emit_record() {
    local -r record_type="${1}"
    shift

    local ts
    if ! ts=$(fn_timestamp); then
        return 1
    fi

    local line
    if ! line=$(fn_build_object \
        "type=${record_type}" \
        "probe=${FN_PROBE}" \
        "surface=${FN_SURFACE}" \
        "ts=${ts}" \
        "${@}"); then
        echo_stderr "${FN_PROBE}: failed to build a ${record_type} record"
        return 1
    fi

    printf '%s\n' "${line}" >>"${FN_RECORDS_FILE}"
    fn_text_line "${record_type}" "${@}"
}

# For a payload a probe already holds as JSON, usually because a jq program
# built it. Same one-line rule: the common fields are merged in front of it and
# nothing is interpolated into the program text.
function fn_emit_object() {
    local -r record_type="${1}"
    local -r payload="${2}"

    local ts
    if ! ts=$(fn_timestamp); then
        return 1
    fi

    local line
    if ! line=$(printf '%s' "${payload}" | jq --compact-output \
        --arg type "${record_type}" \
        --arg probe "${FN_PROBE}" \
        --arg surface "${FN_SURFACE}" \
        --arg ts "${ts}" \
        '{type: $type, probe: $probe, surface: $surface, ts: $ts} + .'); then
        echo_stderr "${FN_PROBE}: failed to build a ${record_type} record"
        return 1
    fi

    printf '%s\n' "${line}" >>"${FN_RECORDS_FILE}"
    fn_text_line "${record_type}" "${payload}"
}

# The mandatory haystack record goes through jq/haystack.jq rather than being
# packed here, so that the key set every consumer relies on is defined once.
function fn_emit_haystack() {
    local ts
    if ! ts=$(fn_timestamp); then
        return 1
    fi

    local arguments
    if ! arguments=$(fn_build_object \
        "probe=${FN_PROBE}" \
        "surface=${FN_SURFACE}" \
        "ts=${ts}" \
        "${@}"); then
        echo_stderr "${FN_PROBE}: failed to build the haystack arguments"
        return 1
    fi

    local line
    if ! line=$(printf '%s' "${arguments}" | fn_jq_run haystack --compact-output); then
        echo_stderr "${FN_PROBE}: failed to build the haystack record"
        return 1
    fi

    printf '%s\n' "${line}" >>"${FN_RECORDS_FILE}"
    fn_text_line "haystack" "${@}"
}

function fn_flush_records() {
    [ -n "${FN_RECORDS_FILE}" ] || return 0

    local format
    format=$(fn_format)

    if [ "${format}" = "jsonl" ]; then
        cat "${FN_RECORDS_FILE}"
    elif [ -n "${FN_TEXT_RENDERER}" ]; then
        fn_jq_run "${FN_TEXT_RENDERER}" --raw-output --slurp "${FN_RECORDS_FILE}"
    else
        cat "${FN_TEXT_FILE}"
    fi
}
