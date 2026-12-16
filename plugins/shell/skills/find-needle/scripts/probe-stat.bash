#!/usr/bin/env bash

# Reports what the filesystem can testify to about a path: inode, link count,
# size, mtime, kind, symlink target, hardlink siblings, extended attributes.
#
# It reports link facts and never resolves them. That two paths are one
# artifact is a register 2 inference, made by the report from these facts; a
# probe that said so itself would be printing an inference as a fact.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-stat.bash"
readonly SURFACE_DEFAULT="filesystem"

ROOT=""
SURFACE="${SURFACE_DEFAULT}"
PATHS=()
XATTR_TOOL=""

function usage() {
    echo_stderr "${PROGRAM} - report the filesystem facts about one or more paths"
    echo_stderr ""
    echo_stderr "  --root DIR             bound the hardlink sibling search to this tree"
    echo_stderr "  --surface NAME         the surface being searched, only 'filesystem'"
    echo_stderr "  --format jsonl|text    records or one block per path"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  Paths are given as positional arguments."
    echo_stderr "  ${PROGRAM} --root ~ ~/wip/app.py"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --root)
            ROOT="${2:-}"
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
            PATHS+=("${1}")
            shift
            ;;
        esac
    done
}

# The default root is whichever of HOME and the path's own top-level directory
# contains it, because -samefile has no index and the walk is the whole cost of
# the run. The haystack record names it, so a slow run is explicable.
function default_root() {
    local -r path="${1}"

    if [ -n "${HOME:-}" ] && [[ "${path}" == "${HOME}"/* ]]; then
        echo "${HOME}"
        return 0
    fi

    local -r stripped="${path#/}"
    echo "/${stripped%%/*}"
}

function validate_arguments() {
    if [ "${#PATHS[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no paths given"
        usage
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${SURFACE}" != "${SURFACE_DEFAULT}" ]; then
        echo_stderr "${PROGRAM}: --surface must be ${SURFACE_DEFAULT}, got '${SURFACE}'"
        return "${FN_EXIT_USAGE}"
    fi

    if [ -n "${ROOT}" ]; then
        local resolved
        if ! resolved=$(cd "${ROOT}" 2>/dev/null && pwd -P); then
            echo_stderr "${PROGRAM}: root is not a readable directory: ${ROOT}"
            return "${FN_EXIT_USAGE}"
        fi
        ROOT="${resolved}"
    else
        ROOT=$(default_root "${PATHS[0]}")
    fi

    if is_cmd_available xattr; then
        XATTR_TOOL="xattr"
    elif is_cmd_available getfattr; then
        XATTR_TOOL="getfattr"
    fi
}

function emit_xattr_facts() {
    local -r path="${1}"
    local listing name value line

    case "${XATTR_TOOL}" in
    xattr)
        listing=$(xattr -l -- "${path}" 2>/dev/null) || return 0
        ;;
    getfattr)
        listing=$(getfattr --dump --absolute-names -- "${path}" 2>/dev/null) || return 0
        ;;
    *)
        return 0
        ;;
    esac

    [ -n "${listing}" ] || return 0

    name=""
    value=""
    while IFS= read -r line; do
        # a binary value is dumped over several indented lines, so a line that
        # does not open a new attribute continues the one before it
        if [[ "${line}" =~ ^([^[:space:]:]+):[[:space:]]?(.*)$ ]]; then
            if [ -n "${name}" ]; then
                fn_emit_record fact "path=${path}" "key=xattr:${name}" "value=${value}" || return 1
            fi
            name="${BASH_REMATCH[1]}"
            value="${BASH_REMATCH[2]}"
        elif [ -n "${name}" ]; then
            value="${value}${line}"
        fi
    done <<<"${listing}"

    if [ -n "${name}" ]; then
        fn_emit_record fact "path=${path}" "key=xattr:${name}" "value=${value}" || return 1
    fi
}

# find -samefile returns the path itself, and a string comparison misses it
# whenever the caller spelled the path another way: through a symlinked root,
# or in another case on a case-insensitive volume, which is how the azure hunt
# recorded a directory as its own sibling. Two names are the same directory
# entry when their parents are one directory and their basenames agree, case
# folded only where that directory itself folds case.
function is_same_entry() {
    local -r a="${1}"
    local -r b="${2}"

    [ "${a%/*}" -ef "${b%/*}" ] || return 1

    local -r a_base="${a##*/}"
    local -r b_base="${b##*/}"
    [ "${a_base}" != "${b_base}" ] || return 0

    [ "${a_base,,}" = "${b_base,,}" ] || return 1
    [[ "${a_base}" =~ [[:alpha:]] ]] || return 1
    [ "${a%/*}/${a_base,,}" -ef "${a%/*}/${a_base^^}" ]
}

# Only a regular file can be hardlinked in the sense a sibling reports: a
# directory's link count is its subdirectory count plus two.
function emit_link_facts() {
    local -r path="${1}"
    local -r nlink="${2}"
    local -r kind="${3}"

    [ "${kind}" = "file" ] || return 0
    ((nlink > 1)) || return 0

    local sibling
    while IFS= read -r sibling; do
        [ -n "${sibling}" ] || continue
        if is_same_entry "${sibling}" "${path}"; then
            continue
        fi
        fn_emit_record fact "path=${path}" "key=colinked_path" "value=${sibling}" || return 1
    done < <(find "${ROOT}" -samefile "${path}" 2>/dev/null || true)
}

function emit_path_facts() {
    local -r path="${1}"

    local fields status=0
    fields=$(fn_stat_fields "${path}") || status="${?}"

    if [ "${status}" -eq 2 ]; then
        echo_stderr "${PROGRAM}: no usable stat dialect"
        return 70
    fi
    if [ "${status}" -ne 0 ]; then
        fn_emit_record reason "path=${path}" "reason=the path does not exist or cannot be read" || return 1
        return 1
    fi

    local inode nlink size mtime kind
    IFS=$'\t' read -r inode nlink size mtime kind <<<"${fields}"

    fn_emit_record fact "path=${path}" "key=inode" "value=${inode}" || return 1
    fn_emit_record fact "path=${path}" "key=nlink" "value=${nlink}" || return 1
    fn_emit_record fact "path=${path}" "key=size" "value=${size}" || return 1
    fn_emit_record fact "path=${path}" "key=mtime" "value=${mtime}" || return 1
    fn_emit_record fact "path=${path}" "key=kind" "value=${kind}" || return 1

    if [ "${kind}" = "symlink" ]; then
        local target exists="false"
        target=$(readlink -- "${path}" 2>/dev/null) || target=""
        if [ -e "${path}" ]; then
            exists="true"
        fi
        fn_emit_record fact "path=${path}" "key=symlink_target" "value=${target}" \
            "target_exists:=${exists}" || return 1
    fi

    emit_link_facts "${path}" "${nlink}" "${kind}" || return 1
    emit_xattr_facts "${path}" || return 1
}

function emit_haystack() {
    local paths_json xattr_json

    paths_json=$(printf '%s\n' "${PATHS[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1

    xattr_json="null"
    if [ -n "${XATTR_TOOL}" ]; then
        xattr_json=$(printf '%s' "${XATTR_TOOL}" | jq --raw-input --compact-output '.') || return 1
    fi

    local dialect
    dialect=$(fn_stat_dialect) || dialect="none"

    fn_emit_haystack \
        "roots:=$(printf '%s' "${ROOT}" | jq --raw-input --compact-output '[.]')" \
        "paths:=${paths_json}" \
        "xattr_tool:=${xattr_json}" \
        "stat_dialect=${dialect}" \
        "entries_considered:=${#PATHS[@]}"
}

function run() {
    fn_set_identity "probe-stat" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight stat find || return "${FN_EXIT_INTERNAL}"
    if ! fn_stat_dialect >/dev/null; then
        echo_stderr "${PROGRAM}: neither GNU nor BSD stat works here; stat is required"
        return "${FN_EXIT_INTERNAL}"
    fi

    fn_open_records || return "${FN_EXIT_INTERNAL}"
    emit_haystack || return "${FN_EXIT_INTERNAL}"

    local path status found=0
    for path in "${PATHS[@]}"; do
        status=0
        emit_path_facts "${path}" || status="${?}"
        if [ "${status}" -eq 70 ]; then
            return "${FN_EXIT_INTERNAL}"
        fi
        if [ "${status}" -eq 0 ]; then
            found=$((found + 1))
        fi
    done

    if [ "${found}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: none of the ${#PATHS[@]} path(s) could be read"
        return "${FN_EXIT_NOTHING}"
    fi

    echo_stderr "${PROGRAM}: reported facts for ${found} of ${#PATHS[@]} path(s)"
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
