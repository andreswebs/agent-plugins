#!/usr/bin/env bash
#
# Fail a guide that still carries the project brief it was probed under.
#
# Usage: brief-check.bash <guide file or directory> <terms file>
#
# The terms file holds one term per line: the project's name, its seed
# organisations and identifiers, its mailbox, any agent string. Blank lines
# and lines starting with '#' are skipped. Every hit is printed on stdout as
# <file>:<line>:<term>; the exit status is 1 when anything hit, 2 on a usage
# error, 0 when the guide is clean.

set -o errexit
set -o nounset
set -o pipefail

function echo_stderr() {
    echo "${*}" >&2
}

function usage() {
    echo_stderr "usage: brief-check.bash <guide file or directory> <terms file>"
}

function check_term() {
    local -r term="${1}"
    shift
    local file
    local line
    local status=0
    for file in "${@}"; do
        while IFS= read -r line; do
            [ -z "${line}" ] && continue
            printf '%s:%s:%s\n' "${file}" "${line%%:*}" "${term}"
            status=1
        done <<<"$(grep -F -i -n -e "${term}" "${file}" || true)"
    done
    return "${status}"
}

function main() {
    if [ "${#}" -ne 2 ]; then
        usage
        return 2
    fi
    local -r guide="${1}"
    local -r terms_file="${2}"
    if [ ! -e "${guide}" ]; then
        echo_stderr "no such guide: ${guide}"
        return 2
    fi
    if [ ! -f "${terms_file}" ] || [ ! -r "${terms_file}" ]; then
        echo_stderr "terms file not readable: ${terms_file}"
        return 2
    fi

    local -a files=()
    local file
    while IFS= read -r file; do
        [ -n "${file}" ] && files+=("${file}")
    done <<<"$(find "${guide}" -type f | sort)"
    if [ "${#files[@]}" -eq 0 ]; then
        echo_stderr "no files under ${guide}"
        return 2
    fi

    local term
    local count=0
    local hits=0
    while IFS= read -r term; do
        [ -z "${term}" ] && continue
        [[ "${term}" == \#* ]] && continue
        count=$((count + 1))
        if ! check_term "${term}" "${files[@]}"; then
            hits=$((hits + 1))
        fi
    done <"${terms_file}"

    if [ "${count}" -eq 0 ]; then
        echo_stderr "terms file holds no terms: ${terms_file}"
        return 2
    fi
    if [ "${hits}" -gt 0 ]; then
        echo_stderr "brief leak: ${hits} of ${count} term(s) found in ${guide}"
        return 1
    fi
    echo_stderr "clean: none of ${count} term(s) found in ${guide}"
    return 0
}

if [[ "${BASH_SOURCE[0]:-${0}}" == "${0}" ]]; then
    main "${@}"
fi
