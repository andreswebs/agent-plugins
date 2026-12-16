#!/usr/bin/env bash

# Not a probe. It exists so that the probe contract is executable before any
# real probe is written, and it is never shipped as one.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=../../scripts/lib.bash
source "${SCRIPT_DIR}/../../scripts/lib.bash"

BEHAVE="hits"
SURFACE="filesystem"
NEEDLES=()

function usage() {
    echo_stderr "probe-contract - a throwaway probe that exercises the probe contract"
    echo_stderr "  --behave hits|nothing|unreachable|crash|paths   what to do"
    echo_stderr "  --surface NAME                            surface being searched"
    echo_stderr "  --needle TEXT                             what is remembered, repeatable"
    echo_stderr "  --format jsonl|text                       output format"
    echo_stderr "  --help                                    this text"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --behave)
            BEHAVE="${2:-}"
            shift 2
            ;;
        --surface)
            SURFACE="${2:-}"
            shift 2
            ;;
        --needle)
            NEEDLES+=("${2:-}")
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
        *)
            echo_stderr "probe-contract: unknown option '${1}'"
            usage
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done
}

function emit_haystack() {
    local needles_json="[]"
    if [ "${#NEEDLES[@]}" -gt 0 ]; then
        if ! needles_json=$(printf '%s\n' "${NEEDLES[@]}" |
            jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'); then
            return 1
        fi
    fi

    fn_emit_record haystack \
        "roots:=$(jq --null-input --compact-output '["."]')" \
        "needles:=${needles_json}" \
        "behave=${BEHAVE}"
}

function run() {
    fn_set_identity "probe-contract" "${SURFACE}"

    fn_preflight fd rg sort || return "${FN_EXIT_INTERNAL}"

    fn_open_records || return "${FN_EXIT_INTERNAL}"

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    case "${BEHAVE}" in
    hits)
        fn_emit_record hit "path=./found.md" "score:=100" || return "${FN_EXIT_INTERNAL}"
        return "${FN_EXIT_HITS}"
        ;;
    nothing)
        return "${FN_EXIT_NOTHING}"
        ;;
    unreachable)
        fn_emit_record reason "reason=the fixture surface is declared unreachable" || return "${FN_EXIT_INTERNAL}"
        return "${FN_EXIT_UNREACHABLE}"
        ;;
    paths)
        local jq_lib
        jq_lib=$(fn_jq_lib_dir) || return "${FN_EXIT_INTERNAL}"
        fn_emit_record fact "key=jq_lib_dir" "value=${jq_lib}" || return "${FN_EXIT_INTERNAL}"
        return "${FN_EXIT_HITS}"
        ;;
    crash)
        echo_stderr "probe-contract: internal failure while searching ${SURFACE}"
        return "${FN_EXIT_INTERNAL}"
        ;;
    *)
        echo_stderr "probe-contract: --behave must be hits, nothing, unreachable, crash or paths"
        return "${FN_EXIT_USAGE}"
        ;;
    esac
}

trap 'fn_flush_records; fn_close_records' EXIT

parse_arguments "${@}" || status="${?}"
if [ -n "${status:-}" ]; then
    if [ "${status}" -eq 100 ]; then
        exit 0
    fi
    exit "${status}"
fi

run || exit "${?}"
