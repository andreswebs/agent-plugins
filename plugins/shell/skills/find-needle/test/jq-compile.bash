#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

JQ_DIR="${1:-${SKILL_DIR}/scripts/jq}"

function echo_stderr() {
    echo "${*}" >&2
}

if ! command -v "jq" >/dev/null 2>&1; then
    echo_stderr "jq not found on PATH"
    exit 1
fi

broken=()
for program in "${JQ_DIR}"/*.jq; do
    [ -e "${program}" ] || continue

    # jq reserves exit code 3 for a compile error. A valid program that
    # iterates its input exits 5 on null input, so "exit 0" would be the wrong
    # check: only 3 means the file does not compile.
    status=0
    # stdin from /dev/null: a program that reads `inputs` would otherwise
    # block on the terminal forever instead of compiling and exiting
    output=$(jq --null-input --library-path "${JQ_DIR}" --from-file "${program}" \
        </dev/null 2>&1) || status="${?}"

    # A module such as lib.jq is only defs, so jq rightly refuses it as a
    # top-level program. Re-check those by including them, which is the only
    # way they are ever loaded.
    if [ "${status}" -eq 3 ] && [[ "${output}" == *"Top-level program not given"* ]]; then
        module="$(basename "${program}" .jq)"
        status=0
        output=$(jq --null-input --library-path "${JQ_DIR}" "include \"${module}\"; empty" \
            </dev/null 2>&1) || status="${?}"
    fi

    if [ "${status}" -eq 3 ]; then
        broken+=("${program}")
        echo_stderr "${program}: does not compile"
        echo_stderr "${output}"
    fi
done

if [ "${#broken[@]}" -gt 0 ]; then
    echo_stderr "jq compile check failed for ${#broken[@]} file(s)"
    exit 1
fi
