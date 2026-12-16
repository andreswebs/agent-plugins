#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

function echo_stderr() {
    echo "${*}" >&2
}

function step() {
    echo_stderr ""
    echo_stderr "==> ${1}"
}

step "shfmt (format check)"
"${SCRIPT_DIR}/shfmt.bash"

step "shellcheck (lint)"
"${SCRIPT_DIR}/shellcheck.bash"

step "jq (compile check)"
"${SCRIPT_DIR}/jq-compile.bash"

step "inline jq (filters belong in files)"
"${SCRIPT_DIR}/inline-jq.bash"

step "bats (tests)"
"${SCRIPT_DIR}/test.bash"

echo_stderr ""
echo_stderr "All checks passed."
