#!/usr/bin/env bash

# Searches Claude Code transcripts for tool calls whose inputs mention the
# needle, after an orienteering pass over the store. A file written by a
# subagent is recorded only in that subagent's own transcript, so a probe that
# globs the top level of a project directory misses it.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-transcript.bash"
readonly SURFACE_DEFAULT="transcript"

SURFACE="${SURFACE_DEFAULT}"
STORE=""
NEEDLES=()
PROJECTS=()
NEWER_THAN=""
OLDER_THAN=""
NEWER_EPOCH=""
OLDER_EPOCH=""

FILES_SCANNED=0
RECORDS_SCANNED=0
MALFORMED_LINES=0
EVENT_COUNT=0

function usage() {
    echo_stderr "${PROGRAM} - find tool calls in agent transcripts that mention the needle"
    echo_stderr ""
    echo_stderr "  --needle TEXT          what you remember of the path or command, repeatable"
    echo_stderr "  --store DIR            the transcript store, default ~/.claude/projects"
    echo_stderr "  --project SLUG         restrict to this project directory, repeatable"
    echo_stderr "  --newer SPEC           only records at or after this date or duration ago"
    echo_stderr "  --older SPEC           only records before it"
    echo_stderr "  --surface NAME         the surface being searched, only 'transcript'"
    echo_stderr "  --format jsonl|text    records or the orienteering block and events"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  A SPEC is an ISO date such as 2026-03-01, or a duration such as 30days."
    echo_stderr "  ${PROGRAM} --needle app.py --needle 'modal run'"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --needle)
            NEEDLES+=("${2:-}")
            shift 2
            ;;
        --store)
            STORE="${2:-}"
            shift 2
            ;;
        --project)
            PROJECTS+=("${2:-}")
            shift 2
            ;;
        --newer)
            NEWER_THAN="${2:-}"
            shift 2
            ;;
        --older)
            OLDER_THAN="${2:-}"
            shift 2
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

function now_epoch() {
    date -u +%s
}

function date_to_epoch() {
    local -r text="${1}"

    if date -u -d "${text}" +%s 2>/dev/null; then
        return 0
    fi
    date -u -j -f '%Y-%m-%d' "${text}" +%s 2>/dev/null
}

# A spec is either an absolute date or a duration back from now. Both end up as
# an epoch so the comparison against a record timestamp is one subtraction.
function spec_to_epoch() {
    local -r spec="${1}"

    if [[ "${spec}" =~ ^([0-9]+)(s|sec|secs|m|min|mins|h|hour|hours|d|day|days|w|week|weeks|month|months|y|year|years)$ ]]; then
        local -r count="${BASH_REMATCH[1]}"
        local seconds
        case "${BASH_REMATCH[2]}" in
        s | sec | secs) seconds=1 ;;
        m | min | mins) seconds=60 ;;
        h | hour | hours) seconds=3600 ;;
        d | day | days) seconds=86400 ;;
        w | week | weeks) seconds=604800 ;;
        month | months) seconds=2592000 ;;
        y | year | years) seconds=31536000 ;;
        *) return 1 ;;
        esac

        local now
        now=$(now_epoch) || return 1
        echo $((now - count * seconds))
        return 0
    fi

    if [[ "${spec}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2} ]]; then
        date_to_epoch "${spec}"
        return "${?}"
    fi

    return 1
}

function iso_to_epoch() {
    local -r text="${1}"

    if date -u -d "${text}" +%s 2>/dev/null; then
        return 0
    fi
    date -u -j -f '%Y-%m-%dT%H:%M:%S' "${text%%.*}" +%s 2>/dev/null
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

    if [ -z "${STORE}" ]; then
        STORE="${FIND_NEEDLE_TRANSCRIPTS_DIR:-${HOME}/.claude/projects}"
    fi

    local spec
    for spec in NEWER_THAN OLDER_THAN; do
        local value="${!spec}"
        [ -n "${value}" ] || continue
        local epoch
        if ! epoch=$(spec_to_epoch "${value}"); then
            echo_stderr "${PROGRAM}: ${spec} is not a valid date or duration: ${value}"
            echo_stderr "${PROGRAM}: try a duration such as '30days', or a date such as '2026-03-01'"
            return "${FN_EXIT_USAGE}"
        fi
        if [ "${spec}" = "NEWER_THAN" ]; then
            NEWER_EPOCH="${epoch}"
        else
            OLDER_EPOCH="${epoch}"
        fi
    done
}

function array_to_json() {
    if [ "${#}" -eq 0 ]; then
        echo "[]"
        return 0
    fi
    printf '%s\n' "${@}" | jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

# Session transcripts sit at <slug>/<uuid>.jsonl and subagent transcripts at
# <slug>/<uuid>/subagents/agent-<id>.jsonl. memory/ and sessions-index.json
# live beside them and are not transcripts.
function transcript_files() {
    local -r kind="${1}"
    local args=("${STORE}" --type f --extension jsonl --absolute-path)

    if [ "${#PROJECTS[@]}" -gt 0 ]; then
        local project
        args=()
        for project in "${PROJECTS[@]}"; do
            if [ -d "${STORE}/${project}" ]; then
                args+=("${STORE}/${project}")
            fi
        done
        if [ "${#args[@]}" -eq 0 ]; then
            return 0
        fi
        args=("${args[@]}" --type f --extension jsonl --absolute-path)
    fi

    local file
    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        case "${file}" in
        */memory/*) continue ;;
        esac
        if [ "${kind}" = "subagent" ]; then
            case "${file}" in
            */subagents/*) echo "${file}" ;;
            esac
        else
            case "${file}" in
            */subagents/*) ;;
            *) echo "${file}" ;;
            esac
        fi
    done < <(fd . "${args[@]}" 2>/dev/null || true)
}

function within_bounds() {
    local -r when="${1}"

    [ -n "${NEWER_EPOCH}${OLDER_EPOCH}" ] || return 0
    [ -n "${when}" ] && [ "${when}" != "null" ] || return 1

    local epoch
    epoch=$(iso_to_epoch "${when}") || return 1

    if [ -n "${NEWER_EPOCH}" ] && [ "${epoch}" -lt "${NEWER_EPOCH}" ]; then
        return 1
    fi
    if [ -n "${OLDER_EPOCH}" ] && [ "${epoch}" -ge "${OLDER_EPOCH}" ]; then
        return 1
    fi
}

function scan_file() {
    local -r file="${1}"
    local -r is_subagent="${2}"

    local line kind when payload
    while IFS= read -r line; do
        [ -n "${line}" ] || continue

        kind=$(printf '%s' "${line}" | jq --raw-output '.kind') || return 1
        if [ "${kind}" = "malformed" ]; then
            MALFORMED_LINES=$((MALFORMED_LINES + 1))
            continue
        fi

        when=$(printf '%s' "${line}" | jq --raw-output '.when | tostring') || return 1
        within_bounds "${when}" || continue

        payload=$(printf '%s' "${line}" | jq --compact-output \
            --arg file "${file}" --argjson sub "${is_subagent}" \
            '. + {file: $file, is_subagent: $sub} | del(.kind)') || return 1

        fn_emit_object event "${payload}" || return 1
        EVENT_COUNT=$((EVENT_COUNT + 1))
    done < <(FIND_NEEDLE_NEEDLES="$(array_to_json "${NEEDLES[@]}")" \
        jq --null-input --raw-input --compact-output \
        --library-path "$(fn_jq_lib_dir)" \
        --from-file "$(fn_jq_lib_dir)/transcript.jq" "${file}" 2>/dev/null || true)
}

function emit_orienteering() {
    local -r projects="${1}"
    local -r sessions="${2}"
    local -r subagents="${3}"
    local -r bytes="${4}"
    local -r oldest="${5}"
    local -r newest="${6}"

    local oldest_json="null" newest_json="null"
    if [ -n "${oldest}" ]; then
        oldest_json=$(printf '%s' "${oldest}" | jq --raw-input --compact-output '.') || return 1
    fi
    if [ -n "${newest}" ]; then
        newest_json=$(printf '%s' "${newest}" | jq --raw-input --compact-output '.') || return 1
    fi

    fn_emit_record orienteering \
        "store=${STORE}" \
        "projects:=${projects}" \
        "session_files:=${sessions}" \
        "subagent_files:=${subagents}" \
        "bytes:=${bytes}" \
        "oldest_ts:=${oldest_json}" \
        "newest_ts:=${newest_json}" \
        "ts_from=file mtime" \
        "harness=claude-code"
}

function emit_haystack() {
    local needles_json projects_json

    needles_json=$(array_to_json "${NEEDLES[@]}") || return 1
    projects_json=$(array_to_json ${PROJECTS[@]+"${PROJECTS[@]}"}) || return 1

    fn_emit_haystack \
        "roots:=$(printf '%s' "${STORE}" | jq --raw-input --compact-output '[.]')" \
        "needles:=${needles_json}" \
        "projects:=${projects_json}" \
        "files:=${FILES_SCANNED}" \
        "records_scanned:=${RECORDS_SCANNED}" \
        "malformed_lines:=${MALFORMED_LINES}" \
        "newer_than=${NEWER_THAN}" \
        "older_than=${OLDER_THAN}" \
        "entries_considered:=${RECORDS_SCANNED}"
}

function run() {
    fn_set_identity "probe-transcript" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight fd rg date || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    if [ ! -d "${STORE}" ]; then
        emit_haystack || return "${FN_EXIT_INTERNAL}"
        fn_emit_record reason \
            "reason=the transcript store does not exist: ${STORE}" || return "${FN_EXIT_INTERNAL}"
        echo_stderr "${PROGRAM}: the transcript store does not exist: ${STORE}"
        echo_stderr "${PROGRAM}: the surface is unreachable, which is not the same as empty"
        return "${FN_EXIT_UNREACHABLE}"
    fi

    local sessions=() subagents=()
    local file
    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        sessions+=("${file}")
    done < <(transcript_files session)
    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        subagents+=("${file}")
    done < <(transcript_files subagent)

    local projects=0
    projects=$(fd . "${STORE}" --max-depth 1 --type d 2>/dev/null | grep --count '' || true)

    local all=(${sessions[@]+"${sessions[@]}"} ${subagents[@]+"${subagents[@]}"})
    local bytes=0 oldest="" newest="" mtime

    if [ "${#all[@]}" -gt 0 ]; then
        for file in "${all[@]}"; do
            local fields
            if ! fields=$(fn_stat_fields "${file}"); then
                continue
            fi
            local size
            size=$(printf '%s' "${fields}" | cut --fields=3)
            mtime=$(printf '%s' "${fields}" | cut --fields=4)
            bytes=$((bytes + size))
            if [ -z "${oldest}" ] || [ "${mtime}" -lt "${oldest}" ]; then
                oldest="${mtime}"
            fi
            if [ -z "${newest}" ] || [ "${mtime}" -gt "${newest}" ]; then
                newest="${mtime}"
            fi
        done
    fi

    local oldest_iso="" newest_iso=""
    if [ -n "${oldest}" ]; then
        oldest_iso=$(date -u -d "@${oldest}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null ||
            date -u -r "${oldest}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)
        newest_iso=$(date -u -d "@${newest}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null ||
            date -u -r "${newest}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)
    fi

    emit_orienteering "${projects}" "${#sessions[@]}" "${#subagents[@]}" \
        "${bytes}" "${oldest_iso}" "${newest_iso}" || return "${FN_EXIT_INTERNAL}"

    # Only files that can match are parsed: rg reads them as bytes, and jq
    # would have to build a value for every record in every session otherwise.
    local candidate_args=(--files-with-matches --ignore-case --fixed-strings --no-messages)
    local needle
    for needle in "${NEEDLES[@]}"; do
        candidate_args+=(--regexp "${needle}")
    done

    if [ "${#all[@]}" -gt 0 ]; then
        while IFS= read -r file; do
            [ -n "${file}" ] || continue
            FILES_SCANNED=$((FILES_SCANNED + 1))
            local lines
            lines=$(grep --count '' "${file}" 2>/dev/null || true)
            RECORDS_SCANNED=$((RECORDS_SCANNED + lines))
            case "${file}" in
            */subagents/*) scan_file "${file}" true || return "${FN_EXIT_INTERNAL}" ;;
            *) scan_file "${file}" false || return "${FN_EXIT_INTERNAL}" ;;
            esac
        done < <(rg "${candidate_args[@]}" -- "${all[@]}" 2>/dev/null || true)
    fi

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${EVENT_COUNT}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no tool call in ${#all[@]} transcript(s) mentions: ${NEEDLES[*]}"
        return "${FN_EXIT_NOTHING}"
    fi

    echo_stderr "${PROGRAM}: reported ${EVENT_COUNT} tool call(s) from ${FILES_SCANNED} transcript(s)"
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
