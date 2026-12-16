#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
SKILL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

WRITE="${WRITE:-false}"

function echo_stderr() {
    echo "${*}" >&2
}

if ! command -v "shfmt" >/dev/null 2>&1; then
    echo_stderr "shfmt not found on PATH: see https://github.com/mvdan/sh"
    exit 1
fi

mode="--diff"
if [ "${WRITE}" = "true" ]; then
    mode="--write"
fi

# find rather than a glob list, so a script added under test/fixtures is
# formatted too; -exec ... + rather than xargs, which needs a GNU-only flag
# to survive paths containing spaces
find "${SKILL_DIR}" -type f \( -name '*.bash' -o -name '*.bats' \) \
    -exec shfmt --indent 4 "${mode}" {} +
