#!/usr/bin/env bash

# A witness is an artifact that exists only as a side effect of an action and
# carries no filename linking it to that action, so name and keyword search
# cannot reach it. This probe matches witness patterns around a located needle
# and emits register 2 inferences.
#
# It emits no facts. Where an inference rests on one, the fact is gathered by
# probe-stat and referenced by key, so a reader who stops after register 1 has
# read only facts.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-witness.bash"
readonly SURFACE_DEFAULT="filesystem"
readonly BUNDLED_TABLE="${SCRIPT_DIR}/witnesses.tsv"
readonly USER_TABLE="${XDG_CONFIG_HOME:-${HOME}/.config}/find-needle/witnesses.tsv"

SURFACE="${SURFACE_DEFAULT}"
TARGET=""
TABLES=()
USE_USER_TABLE="true"

NEEDLE_DIR=""
NEEDLE_NAME=""
NEEDLE_STEM=""
ROWS_JSON="[]"
ROW_COUNT=0
GLOBS_TRIED=0
INFERENCE_COUNT=0

function usage() {
    echo_stderr "${PROGRAM} - infer what happened from the artifacts left beside the needle"
    echo_stderr ""
    echo_stderr "  --table PATH           an extra witness table, repeatable"
    echo_stderr "  --no-user-table        skip the table under the XDG config home"
    echo_stderr "  --surface NAME         the surface being searched, only 'filesystem'"
    echo_stderr "  --format jsonl|text    records or one line per inference"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  The located needle is given as a positional argument."
    echo_stderr "  ${PROGRAM} ~/wip/app.py"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --table)
            TABLES+=("${2:-}")
            shift 2
            ;;
        --no-user-table)
            USE_USER_TABLE="false"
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
            if [ -n "${TARGET}" ]; then
                echo_stderr "${PROGRAM}: takes one path, got '${TARGET}' and '${1}'"
                return "${FN_EXIT_USAGE}"
            fi
            TARGET="${1}"
            shift
            ;;
        esac
    done
}

function validate_arguments() {
    if [ -z "${TARGET}" ]; then
        echo_stderr "${PROGRAM}: give the path of the located needle"
        usage
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${SURFACE}" != "${SURFACE_DEFAULT}" ]; then
        echo_stderr "${PROGRAM}: --surface must be ${SURFACE_DEFAULT}, got '${SURFACE}'"
        return "${FN_EXIT_USAGE}"
    fi

    local resolved
    if resolved=$(realpath --canonicalize-missing "${TARGET}" 2>/dev/null); then
        TARGET="${resolved}"
    fi

    NEEDLE_DIR="$(dirname "${TARGET}")"
    NEEDLE_NAME="$(basename "${TARGET}")"
    NEEDLE_STEM="${NEEDLE_NAME%.*}"

    local table
    for table in ${TABLES[@]+"${TABLES[@]}"}; do
        if ! is_readable_file "${table}"; then
            echo_stderr "${PROGRAM}: witness table is not readable: ${table}"
            return "${FN_EXIT_USAGE}"
        fi
    done
}

function witness_op() {
    printf '%s' "${1}" | fn_jq_run witness --compact-output
}

function load_tables() {
    local files=("${BUNDLED_TABLE}")

    if [ "${USE_USER_TABLE}" = "true" ] && is_readable_file "${USER_TABLE}"; then
        files+=("${USER_TABLE}")
    fi
    files+=(${TABLES[@]+"${TABLES[@]}"})

    local rows="[]" refusals="[]"
    local file text operation parsed

    for file in "${files[@]}"; do
        is_readable_file "${file}" || continue
        text=$(cat "${file}") || return 1
        operation=$(fn_build_object "op=parse" "source=${file}" "text=${text}") || return 1
        parsed=$(witness_op "${operation}") || return 1

        rows=$(jq --null-input --compact-output --argjson a "${rows}" \
            --argjson b "$(printf '%s' "${parsed}" | jq --compact-output '.rows')" '$a + $b') || return 1
        refusals=$(jq --null-input --compact-output --argjson a "${refusals}" \
            --argjson b "$(printf '%s' "${parsed}" | jq --compact-output '.refusals')" '$a + $b') || return 1
    done

    if [ "$(printf '%s' "${refusals}" | jq 'length')" -gt 0 ]; then
        echo_stderr "${PROGRAM}: the witness table is refused:"
        printf '%s' "${refusals}" | jq --raw-output '.[]' >&2
        return "${FN_EXIT_USAGE}"
    fi

    ROWS_JSON="${rows}"
    ROW_COUNT=$(printf '%s' "${rows}" | jq 'length') || return 1
}

function iso_from_epoch() {
    local -r epoch="${1}"

    date -u -d "@${epoch}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null ||
        date -u -r "${epoch}" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null
}

function witness_mtime() {
    local -r path="${1}"
    local fields

    if ! fields=$(fn_stat_fields "${path}"); then
        echo ""
        return 0
    fi
    iso_from_epoch "$(printf '%s' "${fields}" | cut --fields=4)"
}

# A row under the home directory is about a tool, not about a place, so it
# would otherwise fire for every needle on the machine: every service this
# machine has ever been logged into would be offered as an inference about an
# unrelated file. Such a row is admitted only when it is already specific to
# the needle, either because its glob names the needle through {stem} or
# {name}, or because the tool it is about is named somewhere in the needle's
# own path.
function home_row_relates() {
    local -r glob="${1}"
    local -r group="${2}"

    if [[ "${glob}" == *"{stem}"* ]] || [[ "${glob}" == *"{name}"* ]]; then
        return 0
    fi

    local subject="${group}"
    if [ -z "${subject}" ]; then
        # ~/.modal.toml -> modal, ~/.aws/credentials -> aws
        subject="${glob#\~/}"
        subject="${subject#.}"
        subject="${subject%%/*}"
        subject="${subject%%.*}"
    fi

    [ -n "${subject}" ] || return 1
    [[ "${TARGET,,}" == *"${subject,,}"* ]]
}

# The text matched by the first `*`, which is what {group} means: the CPython
# version, the service name, the application that wrote a downloaded file.
function glob_group() {
    local -r pattern="${1}"
    local -r match="${2}"

    [[ "${pattern}" == *"*"* ]] || return 0

    local -r prefix="${pattern%%\**}"
    local after="${pattern#*\*}"
    local -r next_literal="${after%%\**}"

    local remainder="${match#"${prefix}"}"
    if [ -n "${next_literal}" ]; then
        remainder="${remainder%%"${next_literal}"*}"
    fi
    echo "${remainder}"
}

function emit_inference() {
    local -r row="${1}"
    local -r witness="${2}"
    local -r match="${3}"
    local -r group="${4}"

    local mtime
    mtime=$(witness_mtime "${witness}")

    # The facts are named, not restated: probe-stat gathers them and the report
    # cites the run that holds them.
    local rests_on
    rests_on=$(jq --null-input --compact-output \
        --arg witness "${witness}" --arg mtime "${mtime}" --arg needle "${TARGET}" \
        '[{key: "mtime", path: $witness, value: $mtime}, {key: "inode", path: $needle, value: null}]') || return 1

    local candidate operation payload
    candidate=$(printf '%s' "${row}" | jq --compact-output \
        --arg witness "${witness}" \
        --arg match "${match}" \
        --arg group "${group}" \
        --arg mtime "${mtime}" \
        --arg stem "${NEEDLE_STEM}" \
        --arg name "${NEEDLE_NAME}" \
        --arg needle "${TARGET}" \
        --argjson rests_on "${rests_on}" \
        '. + {witness: $witness, match: $match, group: $group, mtime: $mtime, stem: $stem, name: $name, needle: $needle, rests_on: $rests_on}') || return 1

    operation=$(fn_build_object "op=render" "candidate:=${candidate}") || return 1
    payload=$(witness_op "${operation}") || return 1

    fn_emit_object inference "${payload}" || return 1
    INFERENCE_COUNT=$((INFERENCE_COUNT + 1))
}

function expand_template() {
    local text="${1}"

    text="${text//\{stem\}/${NEEDLE_STEM}}"
    text="${text//\{name\}/${NEEDLE_NAME}}"
    echo "${text}"
}

function match_glob_row() {
    local -r row="${1}"
    local -r glob="${2}"

    local pattern base
    # a literal tilde: the table spells home-relative rows that way and the
    # prefix is being detected, not expanded
    # shellcheck disable=SC2088
    if [[ "${glob}" == "~/"* ]]; then
        base="${HOME}"
        pattern=$(expand_template "${glob#\~/}")
    else
        base="${NEEDLE_DIR}"
        pattern=$(expand_template "${glob}")
    fi

    GLOBS_TRIED=$((GLOBS_TRIED + 1))

    local candidates=()
    local previous_nullglob
    previous_nullglob=$(shopt -p nullglob)
    shopt -s nullglob
    # The pattern is data from a table, so it is expanded deliberately here
    # rather than quoted; nothing else on this line is unquoted.
    # shellcheck disable=SC2206
    candidates=(${base}/${pattern})
    eval "${previous_nullglob}"

    local candidate relative group
    for candidate in ${candidates[@]+"${candidates[@]}"}; do
        # nullglob only drops a pattern that has a wildcard in it, so a literal
        # row such as uv.lock survives expansion whether or not the file is
        # there and has to be checked
        [ -e "${candidate}" ] || continue
        relative="${candidate#"${base}/"}"
        group=$(glob_group "${pattern}" "${relative}")
        if [ "${base}" = "${HOME}" ] && ! home_row_relates "${glob}" "${group}"; then
            continue
        fi
        emit_inference "${row}" "${candidate}" "${relative}" "${group}" || return 1
    done
}

function match_contains_row() {
    local -r row="${1}"
    local -r glob="${2}"

    local pattern base
    # a literal tilde: the table spells home-relative rows that way and the
    # prefix is being detected, not expanded
    # shellcheck disable=SC2088
    if [[ "${glob}" == "~/"* ]]; then
        base="${HOME}"
        pattern=$(expand_template "${glob#\~/}")
    else
        base="${NEEDLE_DIR}"
        pattern=$(expand_template "${glob}")
    fi

    GLOBS_TRIED=$((GLOBS_TRIED + 1))

    local candidates=()
    local previous_nullglob
    previous_nullglob=$(shopt -p nullglob)
    shopt -s nullglob
    # shellcheck disable=SC2206
    candidates=(${base}/${pattern})
    eval "${previous_nullglob}"

    local candidate
    for candidate in ${candidates[@]+"${candidates[@]}"}; do
        [ -e "${candidate}" ] || continue
        # a workspace record names the directory it opened, not the file
        if grep --quiet --fixed-strings -- "${NEEDLE_DIR}" "${candidate}" 2>/dev/null ||
            grep --quiet --fixed-strings -- "${TARGET}" "${candidate}" 2>/dev/null; then
            emit_inference "${row}" "${candidate}" "${candidate}" "" || return 1
        fi
    done
}

function match_xattr_row() {
    local -r row="${1}"
    local -r attribute="${2}"

    GLOBS_TRIED=$((GLOBS_TRIED + 1))
    is_cmd_available xattr || return 0

    local value
    value=$(xattr -p "${attribute}" -- "${TARGET}" 2>/dev/null) || return 0
    [ -n "${value}" ] || return 0

    # the quarantine value is semicolon separated and its fourth field, counting
    # from one, is the bundle or application that wrote the file
    local group
    group=$(printf '%s' "${value}" | cut --delimiter=';' --fields=3)
    [ -n "${group}" ] || group="${value}"

    emit_inference "${row}" "${TARGET}" "${attribute}" "${group}" || return 1
}

function emit_haystack() {
    local tables=("${BUNDLED_TABLE}")
    if [ "${USE_USER_TABLE}" = "true" ] && is_readable_file "${USER_TABLE}"; then
        tables+=("${USER_TABLE}")
    fi
    tables+=(${TABLES[@]+"${TABLES[@]}"})

    local tables_json
    tables_json=$(printf '%s\n' "${tables[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1

    fn_emit_haystack \
        "roots:=$(printf '%s' "${NEEDLE_DIR}" | jq --raw-input --compact-output '[.]')" \
        "needle=${TARGET}" \
        "tables:=${tables_json}" \
        "rows:=${ROW_COUNT}" \
        "globs_tried:=${GLOBS_TRIED}" \
        "entries_considered:=${GLOBS_TRIED}"
}

function run() {
    fn_set_identity "probe-witness" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight date || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    load_tables || return "${?}"

    local index total row glob
    total="${ROW_COUNT}"
    for ((index = 0; index < total; index++)); do
        row=$(printf '%s' "${ROWS_JSON}" | jq --compact-output --argjson i "${index}" '.[$i]') ||
            return "${FN_EXIT_INTERNAL}"
        glob=$(printf '%s' "${row}" | jq --raw-output '.glob') || return "${FN_EXIT_INTERNAL}"

        case "${glob}" in
        xattr:*)
            match_xattr_row "${row}" "${glob#xattr:}" || return "${FN_EXIT_INTERNAL}"
            ;;
        contains:*)
            match_contains_row "${row}" "${glob#contains:}" || return "${FN_EXIT_INTERNAL}"
            ;;
        *)
            match_glob_row "${row}" "${glob}" || return "${FN_EXIT_INTERNAL}"
            ;;
        esac
    done

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${INFERENCE_COUNT}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: none of the ${ROW_COUNT} witness row(s) matched around ${TARGET}"
        return "${FN_EXIT_NOTHING}"
    fi

    echo_stderr "${PROGRAM}: reported ${INFERENCE_COUNT} inference(s) from ${ROW_COUNT} witness row(s)"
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
