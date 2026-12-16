#!/usr/bin/env bash

# Step zero: the command a human operator would have typed anyway.
#
# This is not a search, it is a bet. It reaches one surface, states no bounds,
# and nothing may be concluded from its failure. It exists so that a needle
# whose location is already half known costs one probe rather than the whole
# protocol, and it ends by printing the hunt command that turns whatever it
# learned into a record.
#
# It owns no search logic. The probes rank, this renders and hands off.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="find-needle.bash"
readonly VERSION="2.0.0"

# A flag and its value travel as one array element so that a value containing
# whitespace survives being filtered and rebuilt per probe.
readonly SEPARATOR=$'\x1f'

# probe-names walks the whole root by design and takes no haystack or content
# flags, so these are dropped rather than forwarded when --names is asked for.
readonly NAMES_UNSAFE=(--dir --path --all --ext --any-ext --near --lines
    --newer --older)

readonly VALUE_FLAGS=(--root --dir --path --ext --near --exclude --ignore-file
    --newer --older --min --top --lines)
readonly BARE_FLAGS=(--all --any-ext --no-ignore-file --no-default-excludes
    --exclude-nested-repos --fixed-strings)

MODE="content"
PROMOTE="true"
NEEDLES=()
FORWARD_ENTRIES=()
WORK_DIR=""

function cleanup() {
    if [ -n "${WORK_DIR}" ]; then
        rm -rf "${WORK_DIR}"
    fi
}

function usage() {
    echo_stderr "${PROGRAM} - rank files by how many of your words they hold, in one command"
    echo_stderr ""
    echo_stderr "Usage:"
    echo_stderr "  ${PROGRAM} [options] WORD [WORD...]"
    echo_stderr ""
    echo_stderr "  --names                match directory and file names, reading no file"
    echo_stderr "  --near DIR             rank files under DIR higher without excluding any"
    echo_stderr "                         other, repeatable"
    echo_stderr "  --root DIR             where to start, default ~"
    echo_stderr "  --dir NAME             include every directory with this name, default .local"
    echo_stderr "  --path DIR             include this directory verbatim, repeatable"
    echo_stderr "  --all                  search the whole root"
    echo_stderr "  --ext EXT              file extension to read, default md, repeatable"
    echo_stderr "  --min N                report only files matching at least N words"
    echo_stderr "  --top N                report at most N files, 0 for all"
    echo_stderr "  --lines N              matched lines to print per file, 0 for none"
    echo_stderr "  --newer SPEC           only files changed within a duration or since a date"
    echo_stderr "  --older SPEC           only files changed before it"
    echo_stderr "  --exclude GLOB         drop this path and its subtree, repeatable"
    echo_stderr "  --ignore-file PATH     add a .gitignore-format ignore file, repeatable"
    echo_stderr "  --no-ignore-file       skip the default and discovered ignore files"
    echo_stderr "  --no-default-excludes  also walk the caches and vendored trees"
    echo_stderr "  --exclude-nested-repos drop every repository cloned below the root"
    echo_stderr "  --no-promote           omit the closing hunt adopt line"
    echo_stderr "  --help                 this text"
    echo_stderr "  --version              print the version"
    echo_stderr ""
    echo_stderr "  A guess, priced at one probe. It searches one surface and bounds nothing,"
    echo_stderr "  so a miss is not evidence of absence: it only refutes where you looked."
    echo_stderr "  Either outcome is worth recording, and the closing line says how."
    echo_stderr ""
    echo_stderr "  ${PROGRAM} --names gcp-migration"
    echo_stderr "  ${PROGRAM} --near ~/notes migration rollback postgres"
}

function is_in_list() {
    local -r needle="${1}"
    shift

    local item
    for item in "${@}"; do
        [ "${item}" = "${needle}" ] && return 0
    done

    return 1
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        local key="${1}"
        case "${key}" in
        --help)
            usage
            return 100
            ;;
        --version)
            echo "${PROGRAM} ${VERSION}"
            return 100
            ;;
        --names)
            MODE="names"
            shift
            ;;
        --no-promote)
            PROMOTE="false"
            shift
            ;;
        --)
            shift
            NEEDLES+=("${@}")
            break
            ;;
        --*)
            if is_in_list "${key}" "${VALUE_FLAGS[@]}"; then
                if [ "${#}" -lt 2 ]; then
                    echo_stderr "${PROGRAM}: ${key} needs a value"
                    return "${FN_EXIT_USAGE}"
                fi
                FORWARD_ENTRIES+=("${key}${SEPARATOR}${2}")
                shift 2
            elif is_in_list "${key}" "${BARE_FLAGS[@]}"; then
                FORWARD_ENTRIES+=("${key}")
                shift
            else
                echo_stderr "${PROGRAM}: unknown option '${key}'"
                usage
                return "${FN_EXIT_USAGE}"
            fi
            ;;
        *)
            NEEDLES+=("${key}")
            shift
            ;;
        esac
    done
}

function validate_arguments() {
    if [ "${#NEEDLES[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no words given"
        usage
        return "${FN_EXIT_USAGE}"
    fi
}

# Rebuilds the forwarded flags for the probe about to run, dropping the ones
# that probe does not take and saying so, since a flag silently discarded reads
# as a constraint that was applied.
function forwarded_args() {
    local -n out="${1}"
    local entry flag

    for entry in ${FORWARD_ENTRIES[@]+"${FORWARD_ENTRIES[@]}"}; do
        flag="${entry%%"${SEPARATOR}"*}"
        if [ "${MODE}" = "names" ] && is_in_list "${flag}" "${NAMES_UNSAFE[@]}"; then
            echo_stderr "${PROGRAM}: --names reads no file and walks the whole root; ignoring ${flag}"
            continue
        fi
        out+=("${flag}")
        if [[ "${entry}" == *"${SEPARATOR}"* ]]; then
            out+=("${entry#*"${SEPARATOR}"}")
        fi
    done
}

# printf %q is correct and unreadable: it backslash-escapes every space, and
# this line exists to be copied by a person. Single quotes survive the same
# characters while staying legible.
function shell_quote() {
    local -r value="${1}"

    if [[ "${value}" =~ ^[A-Za-z0-9_./:@%+=-]+$ ]]; then
        echo "${value}"
        return 0
    fi

    echo "'${value//\'/\'\\\'\'}'"
}

function quoted_command() {
    local part
    local line=""

    for part in "${@}"; do
        line+=" $(shell_quote "${part}")"
    done

    echo "${line# }"
}

# The handoff. Whatever step zero learned is worth a record, and the difference
# between the two lines is the whole point: a hit is a path to confirm, a miss
# refutes only the ground this command covered.
function print_promote() {
    local -r found="${1}"

    [ "${PROMOTE}" = "true" ] || return 0

    local adopt=("${SCRIPT_DIR}/hunt.bash" adopt)

    if [ -n "${found}" ]; then
        adopt+=(--found "${found}")
    else
        adopt+=(--refuted "$(describe_ground)")
    fi

    local word
    for word in "${NEEDLES[@]}"; do
        adopt+=(--needle "${word}")
    done
    adopt+=(--question "<the question this hunt answers>")

    echo_stderr ""
    echo_stderr "${PROGRAM}: this was a guess, not a search, and it bounded nothing"
    echo_stderr "${PROGRAM}: record it, and continue the hunt from there, with:"
    echo_stderr "  $(quoted_command "${adopt[@]}")"
}

# What the guess actually covered, in the words the searcher used, so the
# refutation names ground rather than a feeling about it.
function describe_ground() {
    local entry flag value
    local parts=()

    for entry in ${FORWARD_ENTRIES[@]+"${FORWARD_ENTRIES[@]}"}; do
        flag="${entry%%"${SEPARATOR}"*}"
        value=""
        if [[ "${entry}" == *"${SEPARATOR}"* ]]; then
            value="${entry#*"${SEPARATOR}"}"
        fi
        case "${flag}" in
        --root | --dir | --path | --ext | --near | --newer | --older)
            parts+=("${flag#--} ${value}")
            ;;
        --all)
            parts+=("the whole root")
            ;;
        esac
    done

    if [ "${#parts[@]}" -eq 0 ]; then
        if [ "${MODE}" = "names" ]; then
            echo "not a name under the default root"
            return 0
        fi
        echo "not in the default haystack"
        return 0
    fi

    local joined
    printf -v joined '%s, ' "${parts[@]}"
    echo "not found with ${joined%, }"
}

function run() {
    local probe="probe-content"
    if [ "${MODE}" = "names" ]; then
        probe="probe-names"
    fi

    local -r probe_path="${SCRIPT_DIR}/${probe}.bash"
    if [ ! -x "${probe_path}" ]; then
        echo_stderr "${PROGRAM}: the ${probe} probe is not installed at ${probe_path}"
        return "${FN_EXIT_INTERNAL}"
    fi

    WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/find-needle.XXXXXX") || return "${FN_EXIT_INTERNAL}"
    local -r records="${WORK_DIR}/records.jsonl"

    local args=()
    forwarded_args args

    local word
    for word in "${NEEDLES[@]}"; do
        args+=(--needle "${word}")
    done

    # FIND_NEEDLE_HUNT is cleared rather than merely unused: with it set the
    # probe refuses to default its haystack, which is exactly the convenience
    # step zero exists to offer. Being outside a hunt is what this command is.
    local status=0
    env -u FIND_NEEDLE_HUNT "${probe_path}" \
        "${args[@]}" --format jsonl >"${records}" || status="${?}"

    case "${status}" in
    0 | 1) ;;
    *)
        return "${status}"
        ;;
    esac

    if [ -s "${records}" ]; then
        fn_jq_run render --raw-output --slurp "${records}" || true
    fi

    local found=""
    if [ "${status}" -eq 0 ] && [ -s "${records}" ]; then
        found=$(fn_jq_run tophit --raw-output --slurp "${records}") || found=""
    fi

    print_promote "${found}"

    return "${status}"
}

trap cleanup EXIT

fn_set_identity "find-needle" "filesystem"
fn_preflight fd rg sort || exit "${FN_EXIT_INTERNAL}"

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
