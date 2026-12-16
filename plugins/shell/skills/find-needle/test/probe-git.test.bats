#!/usr/bin/env bats

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup_file() {
    load 'test_helper'
    find_needle_test_setup
}

setup() {
    load 'test_helper'
    find_needle_test_setup
    build_haystack "${BATS_TEST_TMPDIR}/haystack"
    HAYSTACK="$(cd "${BATS_TEST_TMPDIR}/haystack" && pwd -P)"
    REPO="${HAYSTACK}/repo"
}

function git_probe() {
    probe probe-git --format jsonl "${@}"
}

function fact() {
    local -r key="${1}"
    jq --raw-output --arg k "${key}" \
        'select(.type == "fact") | select(.key == $k) | .value | if type == "array" then join(",") else tostring end'
}

@test "probe-git: a committed file is tracked, with its commits as events" {
    run --separate-stderr git_probe "${REPO}/kept.md"
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | fact repo_root)" "${REPO}"
    assert_equal "$(printf '%s\n' "${records}" | fact tracked)" "true"

    local last events
    last=$(printf '%s\n' "${records}" | fact last_commit)
    [[ "${last}" =~ ^[0-9a-f]{40}\  ]] || fail "last_commit is not a hash and a date: ${last}"

    events=$(printf '%s\n' "${records}" | jq --raw-output --slurp \
        '[.[] | select(.type == "event")] | length')
    local count
    count=$(printf '%s\n' "${records}" | fact commit_count)
    assert_equal "${events}" "${count}"
    [ "${events}" -ge 1 ] || fail "no commit events"
}

@test "probe-git: a file deleted in a later commit names the commit that removed it" {
    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/removed-later.md"
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | fact tracked)" "false"

    local deleted
    deleted=$(printf '%s\n' "${records}" | fact deleted_in)
    [[ "${deleted}" =~ ^[0-9a-f]{40}$ ]] || fail "deleted_in is not a hash: ${deleted}"

    local subject
    subject=$(git -C "${REPO}" log --format=%s --max-count=1 "${deleted}")
    assert_equal "${subject}" "remove the second note"
}

@test "probe-git: a file only on an abandoned branch is found, and HEAD alone would miss it" {
    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/only-on-branch.md"
    assert_success

    local refs
    refs=$(printf '%s\n' "${output}" | fact refs_containing)
    assert_equal "${refs}" "abandoned"

    # the point of --all: the same query against HEAD finds nothing
    run git -C "${REPO}" log --format=%H -- only-on-branch.md
    assert_success
    assert_output ""
}

@test "probe-git: the stash is reported for the file it touches and not for others" {
    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/kept.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact stash_touches)" "stash@{0}"

    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/only-on-branch.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact stash_touches)" ""
}

@test "probe-git: outside a repository the surface is unreachable, and a bad --repo is a usage error" {
    run --separate-stderr git_probe "${HAYSTACK}/notes/agent-introspection/SKILL.md"
    assert_failure 2

    local reason
    reason=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "reason") | .reason')
    [[ "${reason}" == *"not inside a git repository"* ]] || fail "the reason is wrong: ${reason}"

    run --separate-stderr git_probe --repo "${HAYSTACK}/notes" "${HAYSTACK}/notes/x.md"
    assert_failure 64
    [[ "${stderr}" == *"not inside a git repository"* ]] || fail "no usage message: ${stderr}"
}

@test "probe-git: a never-committed file inside the repository exits 1 with the haystack alone" {
    printf '# Untracked\n' >"${REPO}/never-committed.md"

    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/never-committed.md"
    assert_failure 1

    local types
    types=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack"
    [[ "${stderr}" == *"no ref, commit or stash touches it"* ]] || fail "unhelpful message: ${stderr}"
}

@test "probe-git: a needle glob finds a deleted file whose path is only remembered" {
    run --separate-stderr git_probe --repo "${REPO}" --needle removed-later
    assert_success

    local deleted
    deleted=$(printf '%s\n' "${output}" | fact deleted_in)
    [[ "${deleted}" =~ ^[0-9a-f]{40}$ ]] || fail "the glob did not find the deletion: ${deleted}"
}

@test "probe-git: without --fsck the repository is untouched; with it the haystack says so" {
    local before after
    before=$(find "${REPO}/.git" | sort | md5sum || find "${REPO}/.git" | sort | md5)

    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/kept.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .fsck | tostring')" "false"

    after=$(find "${REPO}/.git" | sort | md5sum || find "${REPO}/.git" | sort | md5)
    assert_equal "${after}" "${before}"
    [ ! -d "${REPO}/.git/lost-found" ] || fail "lost-found was created without --fsck"

    run --separate-stderr git_probe --repo "${REPO}" --fsck "${REPO}/kept.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .fsck | tostring')" "true"
}

@test "probe-git: the haystack says every ref was walked" {
    run --separate-stderr git_probe --repo "${REPO}" "${REPO}/kept.md"
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | jq --raw-output 'select(.type == "haystack") | .all_refs | tostring')" "true"

    local walked expected
    walked=$(printf '%s\n' "${records}" | jq --raw-output 'select(.type == "haystack") | .refs_walked')
    expected=$(git -C "${REPO}" for-each-ref --format='%(refname)' | grep --count '')
    assert_equal "${walked}" "${expected}"
}

@test "probe-git: the text format prints facts first, then commits newest first" {
    run bash -c "probe probe-git --format text --repo '${REPO}' '${REPO}/kept.md' 2>/dev/null"
    assert_success
    assert_line --index 0 "  repo_root: ${REPO}"

    local first_fact_index=0 first_commit_index index=0 line
    while IFS= read -r line; do
        case "${line}" in
        *"  20"[0-9][0-9]-*) [ -n "${first_commit_index:-}" ] || first_commit_index="${index}" ;;
        esac
        index=$((index + 1))
    done <<<"${output}"

    [ -n "${first_commit_index:-}" ] || fail "no commit lines in the text table"
    [ "${first_commit_index}" -gt "${first_fact_index}" ] || fail "commits printed before facts"
}
