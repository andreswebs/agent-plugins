#!/usr/bin/env bash

# Searches shell history for commands that mention the needle, after an
# orienteering pass that reports what each history file can and cannot testify
# to. A history probe that cannot say "this file only goes back eleven days"
# produces exactly the false negative this skill exists to prevent.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-shell.bash"
readonly SURFACE_DEFAULT="shell-history"

SURFACE="${SURFACE_DEFAULT}"
NEEDLES=()

ZSH_HISTORY=""
BASH_HISTORY=""
ZSH_SOURCE="default"
BASH_SOURCE_KIND="default"
USE_ZSH="true"
USE_BASH="true"

FILES_READ=()
LINES_SCANNED=0
EVENT_COUNT=0

function usage() {
    echo_stderr "${PROGRAM} - find commands in shell history that mention the needle"
    echo_stderr ""
    echo_stderr "  --needle TEXT          what you remember of the command, repeatable"
    echo_stderr "  --zsh-history PATH     the zsh history file to read"
    echo_stderr "  --bash-history PATH    the bash history file to read"
    echo_stderr "  --no-zsh               skip zsh history"
    echo_stderr "  --no-bash              skip bash history"
    echo_stderr "  --surface NAME         the surface being searched, only 'shell-history'"
    echo_stderr "  --format jsonl|text    records or the orienteering block and events"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  Words given as positional arguments are needles too."
    echo_stderr "  ${PROGRAM} --needle 'modal run'"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --needle)
            NEEDLES+=("${2:-}")
            shift 2
            ;;
        --zsh-history)
            ZSH_HISTORY="${2:-}"
            ZSH_SOURCE="flag"
            shift 2
            ;;
        --bash-history)
            BASH_HISTORY="${2:-}"
            BASH_SOURCE_KIND="flag"
            shift 2
            ;;
        --no-zsh)
            USE_ZSH="false"
            shift
            ;;
        --no-bash)
            USE_BASH="false"
            shift
            ;;
        --surface)
            SURFACE="${2:-}"
            shift 2
            ;;
        --format)
            fn_set_format "${2:-}" || return "${FN_EXIT_USAGE}"
            shift 2
            ;;
        --help)
            usage
            return 100
            ;;
        --*)
            echo_stderr "${PROGRAM}: unknown option '${1}'"
            usage
            return "${FN_EXIT_USAGE}"
            ;;
        *)
            NEEDLES+=("${1}")
            shift
            ;;
        esac
    done
}

# HISTFILE in this process is the calling shell's, which under hunt run is
# whatever launched the agent. Where each path came from is therefore part of
# the record, not an implementation detail.
function resolve_history_paths() {
    if [ -z "${ZSH_HISTORY}" ]; then
        if [ -n "${HISTFILE:-}" ] && [[ "${HISTFILE}" == *zsh* ]]; then
            ZSH_HISTORY="${HISTFILE}"
            ZSH_SOURCE="env"
        else
            ZSH_HISTORY="${HOME}/.zsh_history"
            ZSH_SOURCE="default"
        fi
    fi

    if [ -z "${BASH_HISTORY}" ]; then
        if [ -n "${HISTFILE:-}" ] && [[ "${HISTFILE}" == *bash* ]]; then
            BASH_HISTORY="${HISTFILE}"
            BASH_SOURCE_KIND="env"
        else
            BASH_HISTORY="${HOME}/.bash_history"
            BASH_SOURCE_KIND="default"
        fi
    fi
}

function validate_arguments() {
    if [ "${#NEEDLES[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no needles given"
        usage
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${SURFACE}" != "${SURFACE_DEFAULT}" ]; then
        echo_stderr "${PROGRAM}: --surface must be ${SURFACE_DEFAULT}, got '${SURFACE}'"
        return "${FN_EXIT_USAGE}"
    fi

    resolve_history_paths
}

function epoch_to_iso() {
    local -r epoch="${1}"

    if date -u -d "@${epoch}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null; then
        return 0
    fi
    date -u -r "${epoch}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

# What `sh` resolves to is itself a diagnostic: on this machine it is bash
# wearing another name, and on Linux it is commonly dash, which keeps no
# history at all.
function sh_resolves_to() {
    local candidate
    if ! candidate=$(command -v sh); then
        echo ""
        return 0
    fi

    local resolved
    if resolved=$(readlink -f "${candidate}" 2>/dev/null) && [ -n "${resolved}" ]; then
        echo "${resolved}"
        return 0
    fi
    if resolved=$(readlink "${candidate}" 2>/dev/null) && [ -n "${resolved}" ]; then
        echo "${resolved}"
        return 0
    fi
    echo "${candidate}"
}

function matches_any_needle() {
    local -r text="${1}"
    local -r lowered="${text,,}"
    local needle

    for needle in "${NEEDLES[@]}"; do
        if [[ "${lowered}" == *"${needle,,}"* ]]; then
            return 0
        fi
    done

    return 1
}

function emit_event() {
    local -r shell="${1}"
    local -r file="${2}"
    local -r line_number="${3}"
    local -r epoch="${4}"
    local -r text="${5}"

    matches_any_needle "${text}" || return 0

    local when="null"
    if [ -n "${epoch}" ]; then
        local iso
        if iso=$(epoch_to_iso "${epoch}"); then
            when=$(printf '%s' "${iso}" | jq --raw-input --compact-output '.') || return 1
        fi
    fi

    fn_emit_record event \
        "command=${text}" \
        "when:=${when}" \
        "line:=${line_number}" \
        "file=${file}" \
        "shell=${shell}" || return 1

    EVENT_COUNT=$((EVENT_COUNT + 1))
}

# One pass over the file does both jobs: the counts the orienteering record
# needs and the matching. Reading it twice would be honest but slow on the
# 15,000-line files these actually are.
function scan_zsh() {
    local -r file="${1}"

    local lines=0 timestamped=0 continuations=0 first_timestamped=0
    local oldest="" newest=""
    local in_command="false" pending="" pending_epoch="" pending_line=0
    local line text

    # shellcheck disable=SC2094 # emit_event appends to the record buffer, not to ${file}
    while IFS= read -r line || [ -n "${line}" ]; do
        lines=$((lines + 1))

        if [ "${in_command}" = "false" ]; then
            pending_line="${lines}"
            # zsh writes ': <epoch>:<duration>;<command>' whenever extended
            # history or share-history is on, and a bare command otherwise.
            # The same file routinely holds both, so classification is per
            # line and setopt is never consulted.
            if [[ "${line}" =~ ^:\ ([0-9]+):[0-9]*\;(.*)$ ]]; then
                pending_epoch="${BASH_REMATCH[1]}"
                text="${BASH_REMATCH[2]}"
                timestamped=$((timestamped + 1))
                if [ "${first_timestamped}" -eq 0 ]; then
                    first_timestamped="${lines}"
                fi
                if [ -z "${oldest}" ] || [ "${pending_epoch}" -lt "${oldest}" ]; then
                    oldest="${pending_epoch}"
                fi
                if [ -z "${newest}" ] || [ "${pending_epoch}" -gt "${newest}" ]; then
                    newest="${pending_epoch}"
                fi
            else
                pending_epoch=""
                text="${line}"
            fi
        else
            text="${pending}"$'\n'"${line}"
        fi

        # A trailing backslash is how zsh stores a newline inside a command, so
        # the needle may be split across lines and has to be joined first.
        if [[ "${text}" == *\\ ]]; then
            continuations=$((continuations + 1))
            pending="${text%\\}"
            in_command="true"
            continue
        fi

        in_command="false"
        emit_event "zsh" "${file}" "${pending_line}" "${pending_epoch}" "${text}" || return 1
    done <"${file}"

    if [ "${in_command}" = "true" ]; then
        emit_event "zsh" "${file}" "${pending_line}" "${pending_epoch}" "${pending}" || return 1
    fi

    LINES_SCANNED=$((LINES_SCANNED + lines))
    emit_orienteering "zsh" "${file}" "${ZSH_SOURCE}" "${lines}" "${timestamped}" \
        "${first_timestamped}" "${oldest}" "${newest}" "${continuations}" \
        "${SAVEHIST:-${HISTSIZE:-}}"
}

function scan_bash() {
    local -r file="${1}"

    local lines=0 timestamped=0 continuations=0 first_timestamped=0
    local oldest="" newest=""
    local next_epoch="" line

    # shellcheck disable=SC2094 # emit_event appends to the record buffer, not to ${file}
    while IFS= read -r line || [ -n "${line}" ]; do
        lines=$((lines + 1))

        # bash writes '#<epoch>' before each command only when HISTTIMEFORMAT
        # was set at the time, so a file may be entirely undated.
        if [[ "${line}" =~ ^#([0-9]+)$ ]]; then
            next_epoch="${BASH_REMATCH[1]}"
            timestamped=$((timestamped + 1))
            if [ "${first_timestamped}" -eq 0 ]; then
                first_timestamped="${lines}"
            fi
            if [ -z "${oldest}" ] || [ "${next_epoch}" -lt "${oldest}" ]; then
                oldest="${next_epoch}"
            fi
            if [ -z "${newest}" ] || [ "${next_epoch}" -gt "${newest}" ]; then
                newest="${next_epoch}"
            fi
            continue
        fi

        emit_event "bash" "${file}" "${lines}" "${next_epoch}" "${line}" || return 1
        next_epoch=""
    done <"${file}"

    LINES_SCANNED=$((LINES_SCANNED + lines))
    emit_orienteering "bash" "${file}" "${BASH_SOURCE_KIND}" "${lines}" "${timestamped}" \
        "${first_timestamped}" "${oldest}" "${newest}" "${continuations}" \
        "${HISTFILESIZE:-}"
}

function emit_orienteering() {
    local -r shell="${1}"
    local -r file="${2}"
    local -r origin="${3}"
    local -r lines="${4}"
    local -r timestamped="${5}"
    local -r first_timestamped="${6}"
    local -r oldest="${7}"
    local -r newest="${8}"
    local -r continuations="${9}"
    local -r size_limit="${10}"

    local oldest_json="null" newest_json="null" limit_json="null"
    local first_json="null"

    if [ -n "${oldest}" ]; then
        oldest_json=$(printf '%s' "$(epoch_to_iso "${oldest}")" |
            jq --raw-input --compact-output '.') || return 1
    fi
    if [ -n "${newest}" ]; then
        newest_json=$(printf '%s' "$(epoch_to_iso "${newest}")" |
            jq --raw-input --compact-output '.') || return 1
    fi
    if is_positive_integer "${size_limit}"; then
        limit_json="${size_limit}"
    fi
    if [ "${first_timestamped}" -gt 0 ]; then
        first_json="${first_timestamped}"
    fi

    local resolved
    resolved=$(sh_resolves_to)

    fn_emit_record orienteering \
        "shell=${shell}" \
        "file=${file}" \
        "path_from=${origin}" \
        "exists:=true" \
        "lines:=${lines}" \
        "timestamped_lines:=${timestamped}" \
        "first_timestamped_line:=${first_json}" \
        "oldest_ts:=${oldest_json}" \
        "newest_ts:=${newest_json}" \
        "continuation_lines:=${continuations}" \
        "size_limit:=${limit_json}" \
        "sh_resolves_to=${resolved}"
}

function emit_missing() {
    local -r shell="${1}"
    local -r file="${2}"
    local -r origin="${3}"

    local resolved
    resolved=$(sh_resolves_to)

    fn_emit_record orienteering \
        "shell=${shell}" \
        "file=${file}" \
        "path_from=${origin}" \
        "exists:=false" \
        "lines:=0" \
        "timestamped_lines:=0" \
        "first_timestamped_line:=null" \
        "oldest_ts:=null" \
        "newest_ts:=null" \
        "continuation_lines:=0" \
        "size_limit:=null" \
        "sh_resolves_to=${resolved}"
}

function array_to_json() {
    if [ "${#}" -eq 0 ]; then
        echo "[]"
        return 0
    fi
    printf '%s\n' "${@}" | jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

function emit_haystack() {
    local files_json needles_json

    files_json=$(array_to_json ${FILES_READ[@]+"${FILES_READ[@]}"}) || return 1
    needles_json=$(array_to_json "${NEEDLES[@]}") || return 1

    fn_emit_haystack \
        "roots:=${files_json}" \
        "files:=${#FILES_READ[@]}" \
        "needles:=${needles_json}" \
        "lines_scanned:=${LINES_SCANNED}" \
        "entries_considered:=${LINES_SCANNED}"
}

function run() {
    fn_set_identity "probe-shell" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight date readlink || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    local readable=0
    local tried=()

    if [ "${USE_ZSH}" = "true" ]; then
        tried+=("${ZSH_HISTORY}")
        if is_readable_file "${ZSH_HISTORY}"; then
            FILES_READ+=("${ZSH_HISTORY}")
            readable=$((readable + 1))
            scan_zsh "${ZSH_HISTORY}" || return "${FN_EXIT_INTERNAL}"
        else
            emit_missing "zsh" "${ZSH_HISTORY}" "${ZSH_SOURCE}" || return "${FN_EXIT_INTERNAL}"
        fi
    fi

    if [ "${USE_BASH}" = "true" ]; then
        tried+=("${BASH_HISTORY}")
        if is_readable_file "${BASH_HISTORY}"; then
            FILES_READ+=("${BASH_HISTORY}")
            readable=$((readable + 1))
            scan_bash "${BASH_HISTORY}" || return "${FN_EXIT_INTERNAL}"
        else
            emit_missing "bash" "${BASH_HISTORY}" "${BASH_SOURCE_KIND}" || return "${FN_EXIT_INTERNAL}"
        fi
    fi

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${readable}" -eq 0 ]; then
        fn_emit_record reason \
            "reason=no shell history file could be read: ${tried[*]}" || return "${FN_EXIT_INTERNAL}"
        echo_stderr "${PROGRAM}: no shell history file could be read: ${tried[*]}"
        echo_stderr "${PROGRAM}: the surface is unreachable, which is not the same as empty"
        return "${FN_EXIT_UNREACHABLE}"
    fi

    if [ "${EVENT_COUNT}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no command in ${readable} history file(s) mentions: ${NEEDLES[*]}"
        return "${FN_EXIT_NOTHING}"
    fi

    echo_stderr "${PROGRAM}: reported ${EVENT_COUNT} command(s) from ${LINES_SCANNED} line(s)"
    return "${FN_EXIT_HITS}"
}

trap 'fn_flush_records; fn_close_records' EXIT

status=0
parse_arguments "${@}" || status="${?}"
if [ "${status}" -ne 0 ]; then
    if [ "${status}" -eq 100 ]; then
        exit 0
    fi
    exit "${status}"
fi

validate_arguments || exit "${?}"
run || exit "${?}"
