#!/usr/bin/env bash

# What version control can testify to about a path, across every ref. A needle
# may have lived only on a branch that was merged away or abandoned, so every
# query here uses --all; `git log -- PATH` alone follows the current branch and
# would report a file that still exists as having no history.
#
# This probe reads. It never checks out, commits or stashes, and it writes
# nothing into the repository unless --fsck is given.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-git.bash"
readonly SURFACE_DEFAULT="git"
readonly UNIT_SEPARATOR=$'\x1f'

SURFACE="${SURFACE_DEFAULT}"
REPO=""
TARGET=""
NEEDLES=()
RUN_FSCK="false"

REPO_ROOT=""
PATHSPECS=()
FACT_COUNT=0
EVENT_COUNT=0

function usage() {
    echo_stderr "${PROGRAM} - what version control can testify to about a path"
    echo_stderr ""
    echo_stderr "  --repo DIR             the repository, otherwise discovered from the path"
    echo_stderr "  --needle TEXT          also match paths containing this text, repeatable"
    echo_stderr "  --fsck                 also run git fsck --lost-found, which writes to .git"
    echo_stderr "  --surface NAME         the surface being searched, only 'git'"
    echo_stderr "  --format jsonl|text    records or the facts and commits"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  The path is given as a positional argument."
    echo_stderr "  ${PROGRAM} --needle app.py ~/wip/app.py"
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --repo)
            REPO="${2:-}"
            shift 2
            ;;
        --needle)
            NEEDLES+=("${2:-}")
            shift 2
            ;;
        --fsck)
            RUN_FSCK="true"
            shift
            ;;
        --surface)
            SURFACE="${2:-}"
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
        --*)
            echo_stderr "${PROGRAM}: unknown option '${1}'"
            usage
            return "${FN_EXIT_USAGE}"
            ;;
        *)
            if [ -n "${TARGET}" ]; then
                echo_stderr "${PROGRAM}: takes one path, got '${TARGET}' and '${1}'"
                return "${FN_EXIT_USAGE}"
            fi
            TARGET="${1}"
            shift
            ;;
        esac
    done
}

function discover_repo() {
    local start="${1}"

    if [ ! -d "${start}" ]; then
        start="$(dirname "${start}")"
    fi

    local root
    if ! root=$(git -C "${start}" rev-parse --show-toplevel 2>/dev/null); then
        return 1
    fi
    [ -n "${root}" ] || return 1
    echo "${root}"
}

function validate_arguments() {
    if [ -z "${TARGET}" ] && [ "${#NEEDLES[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: give a path, or at least one --needle to match paths by"
        usage
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${SURFACE}" != "${SURFACE_DEFAULT}" ]; then
        echo_stderr "${PROGRAM}: --surface must be ${SURFACE_DEFAULT}, got '${SURFACE}'"
        return "${FN_EXIT_USAGE}"
    fi

    if [ -n "${REPO}" ]; then
        local root
        if ! root=$(discover_repo "${REPO}"); then
            echo_stderr "${PROGRAM}: --repo is not inside a git repository: ${REPO}"
            return "${FN_EXIT_USAGE}"
        fi
        REPO_ROOT="${root}"
    fi
}

function array_to_json() {
    if [ "${#}" -eq 0 ]; then
        echo "[]"
        return 0
    fi
    printf '%s\n' "${@}" | jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

function emit_fact() {
    local -r key="${1}"
    local -r value="${2}"

    fn_emit_record fact "path=${TARGET}" "repo=${REPO_ROOT}" \
        "key=${key}" "value=${value}" || return 1
    FACT_COUNT=$((FACT_COUNT + 1))
}

function emit_fact_json() {
    local -r key="${1}"
    local -r value="${2}"

    local payload
    payload=$(fn_build_object "path=${TARGET}" "repo=${REPO_ROOT}" \
        "key=${key}" "value:=${value}") || return 1
    fn_emit_object fact "${payload}" || return 1
    FACT_COUNT=$((FACT_COUNT + 1))
}

# A path inside the repository is addressed relative to its root, and a needle
# becomes a glob, which is how a file that no longer exists is found at all.
function build_pathspecs() {
    if [ -n "${TARGET}" ]; then
        local absolute
        if absolute=$(realpath --canonicalize-missing "${TARGET}" 2>/dev/null) ||
            absolute=$(cd "$(dirname "${TARGET}")" 2>/dev/null && printf '%s/%s' "$(pwd -P)" "$(basename "${TARGET}")"); then
            PATHSPECS+=(":(top,literal)${absolute#"${REPO_ROOT}/"}")
        else
            PATHSPECS+=(":(top,literal)${TARGET}")
        fi
    fi

    local needle
    for needle in ${NEEDLES[@]+"${NEEDLES[@]}"}; do
        PATHSPECS+=(":(top,glob)**/*${needle}*")
    done
}

function commits_touching() {
    git -C "${REPO_ROOT}" log --all \
        --format="%H${UNIT_SEPARATOR}%an${UNIT_SEPARATOR}%cI${UNIT_SEPARATOR}%s" \
        -- "${PATHSPECS[@]}" 2>/dev/null || true
}

function refs_containing() {
    local -r commit="${1}"

    git -C "${REPO_ROOT}" for-each-ref --format='%(refname:short)' \
        --contains "${commit}" 2>/dev/null || true
}

function stashes_touching() {
    local stash files

    while IFS= read -r stash; do
        [ -n "${stash}" ] || continue
        files=$(git -C "${REPO_ROOT}" stash show --name-only "${stash}" 2>/dev/null || true)
        local file
        while IFS= read -r file; do
            [ -n "${file}" ] || continue
            if matches_pathspec "${file}"; then
                echo "${stash}"
                break
            fi
        done <<<"${files}"
    done < <(git -C "${REPO_ROOT}" stash list --format='%gd' 2>/dev/null || true)
}

# git has no "does this pathspec match this string" command, so the same two
# shapes the pathspecs are built from are matched here.
function matches_pathspec() {
    local -r candidate="${1}"
    local relative=""

    if [ -n "${TARGET}" ]; then
        local absolute
        absolute=$(realpath --canonicalize-missing "${TARGET}" 2>/dev/null || echo "${TARGET}")
        relative="${absolute#"${REPO_ROOT}/"}"
        if [ "${candidate}" = "${relative}" ]; then
            return 0
        fi
    fi

    local needle
    for needle in ${NEEDLES[@]+"${NEEDLES[@]}"}; do
        if [[ "${candidate}" == *"${needle}"* ]]; then
            return 0
        fi
    done

    return 1
}

function emit_haystack() {
    local needles_json refs_walked

    needles_json=$(array_to_json ${NEEDLES[@]+"${NEEDLES[@]}"}) || return 1
    refs_walked=$(git -C "${REPO_ROOT:-.}" for-each-ref --format='%(refname)' 2>/dev/null |
        grep --count '' || true)

    fn_emit_haystack \
        "roots:=$(printf '%s' "${REPO_ROOT}" | jq --raw-input --compact-output '[.]')" \
        "needles:=${needles_json}" \
        "pathspecs:=$(array_to_json ${PATHSPECS[@]+"${PATHSPECS[@]}"})" \
        "refs_walked:=${refs_walked:-0}" \
        "fsck:=${RUN_FSCK}" \
        "all_refs:=true" \
        "entries_considered:=${refs_walked:-0}"
}

function run() {
    fn_set_identity "probe-git" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight git || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    if [ -z "${REPO_ROOT}" ]; then
        local root
        if ! root=$(discover_repo "${TARGET:-.}"); then
            fn_emit_haystack "roots:=[]" "fsck:=false" "entries_considered:=0" ||
                return "${FN_EXIT_INTERNAL}"
            fn_emit_record reason \
                "reason=${TARGET:-.} is not inside a git repository" || return "${FN_EXIT_INTERNAL}"
            echo_stderr "${PROGRAM}: ${TARGET:-.} is not inside a git repository"
            echo_stderr "${PROGRAM}: the surface is unreachable, which is not the same as empty"
            return "${FN_EXIT_UNREACHABLE}"
        fi
        REPO_ROOT="${root}"
    fi

    build_pathspecs

    if [ "${RUN_FSCK}" = "true" ]; then
        git -C "${REPO_ROOT}" fsck --lost-found >/dev/null 2>&1 || true
    fi

    local commits=()
    local line
    while IFS= read -r line; do
        [ -n "${line}" ] || continue
        commits+=("${line}")
    done < <(commits_touching)

    local stashes=()
    while IFS= read -r line; do
        [ -n "${line}" ] || continue
        stashes+=("${line}")
    done < <(stashes_touching)

    local tracked="false"
    if [ -n "${TARGET}" ] && git -C "${REPO_ROOT}" ls-files --error-unmatch \
        -- "${PATHSPECS[0]}" >/dev/null 2>&1; then
        tracked="true"
    fi

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${#commits[@]}" -eq 0 ] && [ "${#stashes[@]}" -eq 0 ] && [ "${tracked}" = "false" ]; then
        echo_stderr "${PROGRAM}: the path is inside ${REPO_ROOT} but no ref, commit or stash touches it"
        return "${FN_EXIT_NOTHING}"
    fi

    emit_fact "repo_root" "${REPO_ROOT}" || return "${FN_EXIT_INTERNAL}"
    emit_fact_json "tracked" "${tracked}" || return "${FN_EXIT_INTERNAL}"
    emit_fact_json "commit_count" "${#commits[@]}" || return "${FN_EXIT_INTERNAL}"

    local hash author when subject
    if [ "${#commits[@]}" -gt 0 ]; then
        # git log lists newest first, so the last line is the first commit
        IFS="${UNIT_SEPARATOR}" read -r hash author when subject <<<"${commits[0]}"
        emit_fact "last_commit" "${hash} ${when} ${author}: ${subject}" || return "${FN_EXIT_INTERNAL}"

        IFS="${UNIT_SEPARATOR}" read -r hash author when subject <<<"${commits[$((${#commits[@]} - 1))]}"
        emit_fact "first_commit" "${hash} ${when} ${author}: ${subject}" || return "${FN_EXIT_INTERNAL}"
    fi

    local deleted_in=""
    deleted_in=$(git -C "${REPO_ROOT}" log --all --diff-filter=D --format='%H' \
        --max-count=1 -- "${PATHSPECS[@]}" 2>/dev/null || true)
    if [ -n "${deleted_in}" ]; then
        emit_fact "deleted_in" "${deleted_in}" || return "${FN_EXIT_INTERNAL}"
    else
        emit_fact_json "deleted_in" "null" || return "${FN_EXIT_INTERNAL}"
    fi

    local refs=()
    local commit ref
    for line in ${commits[@]+"${commits[@]}"}; do
        commit="${line%%"${UNIT_SEPARATOR}"*}"
        while IFS= read -r ref; do
            [ -n "${ref}" ] || continue
            refs+=("${ref}")
        done < <(refs_containing "${commit}")
    done
    local refs_json
    refs_json=$(array_to_json ${refs[@]+"${refs[@]}"} | jq --compact-output 'unique') ||
        return "${FN_EXIT_INTERNAL}"
    emit_fact_json "refs_containing" "${refs_json}" || return "${FN_EXIT_INTERNAL}"

    local stashes_json
    stashes_json=$(array_to_json ${stashes[@]+"${stashes[@]}"}) || return "${FN_EXIT_INTERNAL}"
    emit_fact_json "stash_touches" "${stashes_json}" || return "${FN_EXIT_INTERNAL}"

    for line in ${commits[@]+"${commits[@]}"}; do
        IFS="${UNIT_SEPARATOR}" read -r hash author when subject <<<"${line}"
        fn_emit_record event \
            "command=git commit ${hash}" \
            "when=${when}" \
            "author=${author}" \
            "subject=${subject}" \
            "commit=${hash}" \
            "file=${REPO_ROOT}" || return "${FN_EXIT_INTERNAL}"
        EVENT_COUNT=$((EVENT_COUNT + 1))
    done

    echo_stderr "${PROGRAM}: reported ${FACT_COUNT} fact(s) and ${EVENT_COUNT} commit(s) from ${REPO_ROOT}"
    return "${FN_EXIT_HITS}"
}

trap 'fn_flush_records; fn_close_records' EXIT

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
