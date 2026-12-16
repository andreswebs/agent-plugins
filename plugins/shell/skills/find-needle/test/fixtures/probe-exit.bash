#!/usr/bin/env bash

# Not a probe. A test copies it into scripts/ as probe-fixture.bash so that
# hunt run can be driven to any contract exit code, including the ones a
# working probe never reaches. It resolves lib.bash beside itself, which is
# why it cannot simply be run from the fixtures directory.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=../../scripts/lib.bash
source "${SCRIPT_DIR}/lib.bash"

WANTED_EXIT=0
SURFACE="filesystem"

function usage() {
    echo_stderr "probe-exit - exit with a chosen contract code"
    echo_stderr "  --exit N               the code to exit with"
    echo_stderr "  --surface NAME         the surface being searched"
    echo_stderr "  --format jsonl|text    output format"
    echo_stderr "  --help                 this text"
}

while [ "${#}" -gt 0 ]; do
    case "${1}" in
    --exit)
        WANTED_EXIT="${2:-}"
        shift 2
        ;;
    --surface)
        SURFACE="${2:-}"
        shift 2
        ;;
    --format)
        fn_set_format "${2:-}" || exit "${FN_EXIT_USAGE}"
        shift 2
        ;;
    --help)
        usage
        exit 0
        ;;
    *)
        echo_stderr "probe-exit: unknown option '${1}'"
        exit "${FN_EXIT_USAGE}"
        ;;
    esac
done

trap 'fn_flush_records; fn_close_records' EXIT

fn_set_identity "probe-exit" "${SURFACE}"
fn_open_records || exit "${FN_EXIT_INTERNAL}"
fn_emit_haystack "roots:=[]" "entries_considered:=0" || exit "${FN_EXIT_INTERNAL}"

case "${WANTED_EXIT}" in
0)
    fn_emit_record hit "path=/planted/by/the/fixture" "score:=1" || exit "${FN_EXIT_INTERNAL}"
    ;;
2)
    fn_emit_record reason "reason=the fixture surface is declared unreachable" ||
        exit "${FN_EXIT_INTERNAL}"
    ;;
70)
    echo_stderr "probe-exit: internal failure while searching ${SURFACE}"
    ;;
esac

exit "${WANTED_EXIT}"
