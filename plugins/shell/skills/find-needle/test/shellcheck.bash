#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

function echo_stderr() {
    echo "${*}" >&2
}

if ! command -v "shellcheck" >/dev/null 2>&1; then
    echo_stderr "shellcheck not found on PATH: see https://www.shellcheck.net"
    exit 1
fi

# -exec ... + rather than a pipe into xargs, which needs a GNU-only flag to
# handle paths containing spaces
# --external-sources so the `source=` directive on every `source lib.bash`
# line is followed, and SCRIPTDIR so it resolves next to the sourcing file
find "${SKILL_DIR}" -type f \( -name '*.bash' -o -name '*.bats' \) \
    -exec shellcheck --shell=bash --external-sources --source-path=SCRIPTDIR {} +
