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
    HAYSTACK="${BATS_TEST_TMPDIR}/haystack"
    build_haystack "${HAYSTACK}"
}

@test "fixture: both planted needles exist, each with its three distinct keywords" {
    local -r skill="${HAYSTACK}/notes/agent-introspection/SKILL.md"
    local -r plan="${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"

    [ -f "${skill}" ] || fail "missing needle: ${skill}"
    [ -f "${plan}" ] || fail "missing needle: ${plan}"

    local keyword
    for keyword in introspection chaosphere orienteering; do
        grep --quiet "${keyword}" "${skill}" || fail "${skill} lacks '${keyword}'"
    done
    for keyword in migration rollback cutover; do
        grep --quiet "${keyword}" "${plan}" || fail "${plan} lacks '${keyword}'"
    done
}

@test "fixture: every noise directory holds a copy of a needle" {
    local noise
    for noise in "node_modules/copied" ".git/copied" ".venv/copied" \
        "Library/Caches/copied" "Code/User/History/abc123" \
        "vendor/copied" ".terraform/copied"; do
        [ -f "${HAYSTACK}/${noise}/SKILL.md" ] || fail "missing noise copy: ${noise}"
        grep --quiet "chaosphere" "${HAYSTACK}/${noise}/SKILL.md" ||
            fail "the noise copy is not a copy of the needle: ${noise}"
    done
}

@test "fixture: the hardlink pair is one inode with a link count of two" {
    local -r a="${HAYSTACK}/wip/app.py"
    local -r b="${HAYSTACK}/notes/modal/.assets/app.py"

    local inode_a inode_b nlink
    inode_a=$(fixture_stat_field "${a}" inode)
    inode_b=$(fixture_stat_field "${b}" inode)
    nlink=$(fixture_stat_field "${a}" nlink)

    assert_equal "${inode_a}" "${inode_b}"
    assert_equal "${nlink}" "2"
}

@test "fixture: the pycache entry sits beside the working copy" {
    local matches
    matches=$(find "${HAYSTACK}/wip/__pycache__" -name 'app.cpython-*.pyc' | wc -l | tr -d ' ')
    assert_equal "${matches}" "1"
}

@test "fixture: one symlink resolves and one dangles" {
    [ -L "${HAYSTACK}/links/to-needle.md" ] || fail "to-needle.md is not a symlink"
    [ -f "${HAYSTACK}/links/to-needle.md" ] || fail "to-needle.md does not resolve"
    [ -L "${HAYSTACK}/links/dangling.md" ] || fail "dangling.md is not a symlink"
    if [ -e "${HAYSTACK}/links/dangling.md" ]; then
        fail "dangling.md resolves, so it is not dangling"
    fi
}

@test "fixture: the zsh history switches format partway with continuations on each side" {
    local -r file="${HAYSTACK}/history/zsh_history"
    [ -f "${file}" ] || fail "missing zsh history"

    local switch_line
    switch_line=$(grep --line-number --max-count=1 '^: [0-9]*:[0-9]*;' "${file}" | cut --delimiter=: --fields=1)
    [ -n "${switch_line}" ] || fail "no extended-format line"
    [ "${switch_line}" -gt 1 ] || fail "the history starts extended, so there is no switch"

    local bare_continuations extended_continuations
    bare_continuations=$(head --lines="$((switch_line - 1))" "${file}" | grep --count '\\$' || true)
    extended_continuations=$(tail --lines="+${switch_line}" "${file}" | grep --count '\\$' || true)

    [ "${bare_continuations}" -ge 3 ] || fail "only ${bare_continuations} continuations before the switch"
    [ "${extended_continuations}" -ge 3 ] || fail "only ${extended_continuations} continuations after the switch"

    grep --quiet 'modal run wip/app.py' "${file}" || fail "the modal run entry is missing"
}

@test "fixture: exactly one of the two bash histories carries epoch comments" {
    local -r bare="${HAYSTACK}/history/bash_history_bare"
    local -r stamped="${HAYSTACK}/history/bash_history_timestamped"

    [ -f "${bare}" ] || fail "missing bare bash history"
    [ -f "${stamped}" ] || fail "missing timestamped bash history"

    run grep --count '^#[0-9][0-9]*$' "${bare}"
    assert_failure

    run grep --count '^#[0-9][0-9]*$' "${stamped}"
    assert_success
    assert_output "2"
}

@test "fixture: the transcript tree carries a session, a subagent, memory and an index" {
    local -r store="${HAYSTACK}/transcripts/${FIXTURE_SLUG}"
    local -r session="${store}/${FIXTURE_SESSION}.jsonl"
    local -r subagent="${store}/${FIXTURE_SESSION}/subagents/agent-x.jsonl"

    [ -d "${store}/memory" ] || fail "missing memory directory"
    [ -f "${HAYSTACK}/transcripts/sessions-index.json" ] || fail "missing sessions index"

    local line
    while IFS= read -r line; do
        printf '%s' "${line}" | jq --exit-status 'type == "object"' >/dev/null ||
            fail "transcript line is not a JSON object: ${line}"
    done <"${session}"

    run jq --raw-output --slurp '[.[] | select(.type == "assistant") | .message.content[] | select(.name == "Bash") | .input.command] | join(",")' "${session}"
    assert_success
    assert_output "modal run wip/app.py"

    run jq --raw-output '.message.content[] | select(.name == "Write") | .input.file_path' "${subagent}"
    assert_success
    assert_output "${HAYSTACK}/notes/agent-introspection/SKILL.md"
}

@test "fixture: the repository carries a deletion, an abandoned branch and one stash" {
    local -r repo="${HAYSTACK}/repo"

    run git -C "${repo}" log --all --diff-filter=D --name-only --format=
    assert_success
    assert_output --partial "removed-later.md"

    run git -C "${repo}" stash list
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | grep --count 'stash@')" "1"

    run bash -c "git -C '${repo}' rev-list --all | while read -r sha; do git -C '${repo}' ls-tree --name-only -r \"\${sha}\"; done | sort --unique"
    assert_success
    assert_output --partial "only-on-branch.md"

    run git -C "${repo}" branch --list --format='%(refname:short)'
    assert_output --partial "abandoned"
}

@test "fixture: the two needles sit at opposite ends of the age spread" {
    local recent old now
    recent=$(fixture_mtime "${HAYSTACK}/notes/agent-introspection/SKILL.md")
    old=$(fixture_mtime "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md")
    now=$(date -u +%s)

    [ $((now - recent)) -lt 86400 ] || fail "the recent needle is not recent: ${recent}"
    [ $((now - old)) -gt $((365 * 86400)) ] || fail "the old needle is not old: ${old}"
}

@test "fixture: building twice into the same directory refuses rather than merging" {
    run build_haystack "${HAYSTACK}"
    assert_failure
    assert_output --partial "already exists"
}

@test "fixture: the builder works with only BSD touch, stat, date and ln on PATH" {
    local bsd="${BATS_TEST_TMPDIR}/bsd-bin"
    mkdir -p "${bsd}"

    local tool
    for tool in touch stat date ln; do
        [ -x "/usr/bin/${tool}" ] || [ -x "/bin/${tool}" ] || skip "no BSD ${tool} on this machine"
        if [ -x "/usr/bin/${tool}" ]; then
            ln -s "/usr/bin/${tool}" "${bsd}/${tool}"
        else
            ln -s "/bin/${tool}" "${bsd}/${tool}"
        fi
    done

    local -r second="${BATS_TEST_TMPDIR}/haystack-bsd"
    PATH="${bsd}:${PATH}" run build_haystack "${second}"
    assert_success

    [ -f "${second}/wip/app.py" ] || fail "the BSD build planted no hardlink pair"
    assert_equal "$(PATH="${bsd}:${PATH}" fixture_stat_field "${second}/wip/app.py" nlink)" "2"

    # BSD date takes -d as a daylight-saving value, so the epoch conversion has
    # to fall through to -r; a wrong stamp would leave the old needle recent
    local old now
    old=$(PATH="${bsd}:${PATH}" fixture_mtime "${second}/projects/alpha/.local/plans/migration-rollback.md")
    now=$(date -u +%s)
    [ $((now - old)) -gt $((365 * 86400)) ] || fail "the BSD build left the old needle recent: ${old}"
}

@test "fixture: the builder runs clean under nounset" {
    local -r third="${BATS_TEST_TMPDIR}/haystack-nounset"

    run bash -u -c "build_haystack '${third}'"
    assert_success
    [ -f "${third}/notes/agent-introspection/SKILL.md" ] || fail "nounset build planted no needle"
}
