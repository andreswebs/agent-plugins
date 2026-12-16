#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

function echo_stderr() {
    echo "${*}" >&2
}

# bats_load_library resolves against BATS_LIB_PATH, which most installs leave
# unset. The helper libraries usually sit in the lib directory of whatever
# prefix bats itself was installed under, so derive it rather than naming one.
function detect_bats_lib_path() {
    local candidates=()

    local bats_bin
    if bats_bin=$(command -v bats); then
        candidates+=("$(cd "$(dirname "${bats_bin}")/.." >/dev/null 2>&1 && pwd)/lib")
    fi
    candidates+=("/usr/lib" "/usr/lib/bats" "${HOME}/.local/lib")

    local candidate
    for candidate in "${candidates[@]}"; do
        if [ -d "${candidate}/bats-support" ]; then
            echo "${candidate}"
            return 0
        fi
    done

    return 1
}

if ! command -v "bats" >/dev/null 2>&1; then
    echo_stderr "bats not found on PATH"
    echo_stderr "install bats-core, plus the bats-support, bats-assert and bats-file libraries"
    exit 1
fi

if [ -z "${BATS_LIB_PATH:-}" ]; then
    if ! BATS_LIB_PATH=$(detect_bats_lib_path); then
        echo_stderr "could not locate the bats helper libraries"
        echo_stderr "set BATS_LIB_PATH to the directory holding bats-support, bats-assert and bats-file"
        exit 1
    fi
fi
export BATS_LIB_PATH

missing_libraries=()
for library in "bats-support" "bats-assert" "bats-file"; do
    if [ ! -d "${BATS_LIB_PATH}/${library}" ]; then
        missing_libraries+=("${library}")
    fi
done

if [ "${#missing_libraries[@]}" -gt 0 ]; then
    echo_stderr "missing under BATS_LIB_PATH=${BATS_LIB_PATH}:"
    for library in "${missing_libraries[@]}"; do
        echo_stderr "  - ${library}"
    done
    exit 1
fi

bats "${@:-${SCRIPT_DIR}}"
