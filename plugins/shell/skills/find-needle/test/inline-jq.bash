#!/usr/bin/env bash

# Keeps jq out of bash strings. A filter may stay inline only when it is one
# line, defines no function, and does nothing but pack --arg values into an
# object; anything else belongs in scripts/jq and is loaded with --from-file.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

targets=("${@}")
if [ "${#targets[@]}" -eq 0 ]; then
    targets=("${SKILL_DIR}"/scripts/*.bash)
fi

function echo_stderr() {
    echo "${*}" >&2
}

function count_char() {
    local -r text="${1}"
    local -r char="${2}"
    local stripped="${text//"${char}"/}"

    echo $((${#text} - ${#stripped}))
}

violations=0

for target in "${targets[@]}"; do
    [ -e "${target}" ] || continue

    number=0
    while IFS= read -r line; do
        number=$((number + 1))

        [[ "${line}" == *"jq "* ]] || continue
        [[ "${line}" != *"--from-file"* ]] || continue
        # the checker and the version probe are not filters
        [[ "${line}" != *"jq --version"* ]] || continue
        [[ "${line}" != *"jq not found"* ]] || continue

        reason=""
        if [[ "${line}" == *"def "* ]]; then
            reason="defines a function"
        elif [[ "${line}" == *"select("* ]]; then
            reason="contains select("
        else
            quotes=$(count_char "${line}" "'")
            if [ $((quotes % 2)) -ne 0 ]; then
                reason="the program spans more than one line"
            fi
        fi

        if [ -n "${reason}" ]; then
            violations=$((violations + 1))
            echo_stderr "${target}:${number}: inline jq ${reason}"
            echo_stderr "  ${line}"
        fi
    done <"${target}"
done

if [ "${violations}" -gt 0 ]; then
    echo_stderr "inline jq check failed: ${violations} violation(s)"
    echo_stderr "move the filter into scripts/jq and load it with --from-file"
    exit 1
fi
