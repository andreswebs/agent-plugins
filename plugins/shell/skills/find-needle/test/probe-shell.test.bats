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
    ZSH_FILE="${HAYSTACK}/history/zsh_history"
    BARE_FILE="${HAYSTACK}/history/bash_history_bare"
    STAMPED_FILE="${HAYSTACK}/history/bash_history_timestamped"
}

function shell_probe() {
    probe probe-shell --format jsonl "${@}"
}

function zsh_only() {
    shell_probe --zsh-history "${ZSH_FILE}" --no-bash "${@}"
}

function orienteering_field() {
    local -r shell="${1}"
    local -r field="${2}"
    jq --raw-output --arg s "${shell}" --arg f "${field}" \
        'select(.type == "orienteering") | select(.shell == $s) | .[$f] | tostring'
}

@test "probe-shell: a dated command in zsh history becomes an event with an ISO timestamp" {
    run --separate-stderr zsh_only --needle 'modal run'
    assert_success

    local command when
    command=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .command')
    when=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .when')

    assert_equal "${command}" "modal run wip/app.py"
    [[ "${when}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] ||
        fail "the event carries no ISO timestamp: ${when}"
}

@test "probe-shell: the orienteering record says where the format switches and how far back it goes" {
    run --separate-stderr zsh_only --needle 'modal run'
    assert_success

    local -r records="${output}"

    local expected_timestamped expected_continuations expected_lines switch_line
    expected_timestamped=$(grep --count '^: [0-9]*:[0-9]*;' "${ZSH_FILE}")
    expected_continuations=$(grep --count '\\$' "${ZSH_FILE}")
    expected_lines=$(wc -l <"${ZSH_FILE}" | tr -d ' ')
    switch_line=$(grep --line-number --max-count=1 '^: [0-9]*:[0-9]*;' "${ZSH_FILE}" |
        cut --delimiter=: --fields=1)

    assert_equal "$(printf '%s\n' "${records}" | orienteering_field zsh lines)" "${expected_lines}"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field zsh timestamped_lines)" "${expected_timestamped}"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field zsh first_timestamped_line)" "${switch_line}"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field zsh continuation_lines)" "${expected_continuations}"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field zsh path_from)" "flag"

    # a file that only goes back so far is the finding, so both ends are named
    local oldest newest
    oldest=$(printf '%s\n' "${records}" | orienteering_field zsh oldest_ts)
    newest=$(printf '%s\n' "${records}" | orienteering_field zsh newest_ts)
    [ "${oldest}" != "null" ] || fail "no oldest timestamp"
    [ "${newest}" != "null" ] || fail "no newest timestamp"
    [[ "${oldest}" < "${newest}" ]] || fail "oldest ${oldest} is not before newest ${newest}"
}

@test "probe-shell: a command from the bare half of the file is undated, not absent" {
    run --separate-stderr zsh_only --needle 'project-3'
    assert_success

    local when line
    when=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .when | tostring' | head --lines=1)
    line=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .line' | head --lines=1)

    assert_equal "${when}" "null"
    [ "${line}" -lt 205 ] || fail "the match came from the extended half: line ${line}"

    run bash -c "probe probe-shell --format text --zsh-history '${ZSH_FILE}' --no-bash --needle project-3 2>/dev/null"
    assert_output --partial "undated"
}

@test "probe-shell: a needle on a continuation line yields the whole joined command" {
    # 'projects/alpha' sits only on the continuation line, so a probe that read
    # lines independently would report a fragment with no command in it
    run --separate-stderr zsh_only --needle 'projects/alpha'
    assert_success

    # the command itself spans two lines, so `head -1` on the raw output would
    # truncate it and prove the opposite of what this test is about
    local command
    command=$(printf '%s\n' "${output}" |
        jq --raw-output --slurp 'first(.[] | select(.type == "event")) | .command')
    [[ "${command}" == *"grep --recursive migration"* ]] || fail "the command half is missing: ${command}"
    [[ "${command}" == *"projects/alpha"* ]] || fail "the continuation half is missing: ${command}"

    local line_count
    line_count=$(printf '%s\n' "${command}" | grep --count '' || true)
    [ "${line_count}" -eq 2 ] || fail "the command survived as ${line_count} line(s), not two"
}

@test "probe-shell: an undated bash history yields undated events, a dated one dated events" {
    run --separate-stderr shell_probe --no-zsh --bash-history "${BARE_FILE}" --needle 'modal deploy'
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | orienteering_field bash timestamped_lines)" "0"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .when | tostring')" "null"

    run --separate-stderr shell_probe --no-zsh --bash-history "${STAMPED_FILE}" --needle 'modal deploy'
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | orienteering_field bash timestamped_lines)" "2"

    local when
    when=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .when')
    [[ "${when}" =~ ^[0-9]{4} ]] || fail "the dated history produced no timestamp: ${when}"
}

@test "probe-shell: --no-zsh reads only the bash file and says so in the haystack" {
    run --separate-stderr shell_probe --no-zsh --bash-history "${STAMPED_FILE}" --needle modal
    assert_success

    run --separate-stderr shell_probe --no-zsh --bash-history "${STAMPED_FILE}" --needle modal
    local roots
    roots=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .roots | join(",")')
    assert_equal "${roots}" "${STAMPED_FILE}"

    local shells
    shells=$(printf '%s\n' "${output}" | jq --raw-output --slurp \
        '[.[] | select(.type == "orienteering") | .shell] | join(",")')
    assert_equal "${shells}" "bash"
}

@test "probe-shell: no readable history file is unreachable, with both paths named" {
    run --separate-stderr shell_probe \
        --zsh-history "${HAYSTACK}/nowhere/zsh" \
        --bash-history "${HAYSTACK}/nowhere/bash" \
        --needle modal
    assert_failure 2

    local reason
    reason=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "reason") | .reason')
    [[ "${reason}" == *"nowhere/zsh"* ]] || fail "the reason omits the zsh path: ${reason}"
    [[ "${reason}" == *"nowhere/bash"* ]] || fail "the reason omits the bash path: ${reason}"

    # the orienteering records still say the files do not exist, which is the
    # difference between an unreachable surface and an empty one
    run --separate-stderr shell_probe \
        --zsh-history "${HAYSTACK}/nowhere/zsh" \
        --bash-history "${HAYSTACK}/nowhere/bash" \
        --needle modal
    assert_equal "$(printf '%s\n' "${output}" | orienteering_field zsh exists)" "false"
}

@test "probe-shell: every orienteering record says what sh resolves to" {
    run --separate-stderr zsh_only --needle 'modal run'
    assert_success

    local resolved
    resolved=$(printf '%s\n' "${output}" | orienteering_field zsh sh_resolves_to)
    [ -n "${resolved}" ] || fail "sh_resolves_to is empty"
    [ "${resolved}" != "null" ] || fail "sh_resolves_to is null"
    [ -e "${resolved}" ] || fail "sh_resolves_to names nothing that exists: ${resolved}"
}

@test "probe-shell: the text format puts the orienteering block first and undated events last" {
    run bash -c "probe probe-shell --format text --zsh-history '${ZSH_FILE}' --no-bash --needle 'modal run' --needle project-3 2>/dev/null"
    assert_success
    assert_line --index 0 "what zsh can testify to:"

    local dated_index undated_index index=0 line
    while IFS= read -r line; do
        case "${line}" in
        *undated*) undated_index="${index}" ;;
        *20[0-9][0-9]-*) dated_index="${index}" ;;
        esac
        index=$((index + 1))
    done <<<"${output}"

    [ -n "${dated_index:-}" ] || fail "no dated event line"
    [ -n "${undated_index:-}" ] || fail "no undated event line"
    [ "${undated_index}" -gt "${dated_index}" ] || fail "undated events sorted before dated ones"
}

@test "probe-shell: --help lists every flag and no flag that does not exist" {
    run --separate-stderr probe probe-shell --help
    assert_success
    assert_output ""

    local -r help="${stderr}"
    local flag
    for flag in --needle --zsh-history --bash-history --no-zsh --no-bash --surface --format --help; do
        [[ "${help}" == *"${flag}"* ]] || fail "--help omits ${flag}"
    done

    local parsed mentioned named
    parsed=$(grep --extended-regexp '^ +(--[a-z-]+ \| )*--[a-z-]+\)$' \
        "${SKILL_ROOT}/scripts/probe-shell.bash" | tr --delete ' )' | tr '|' '\n' | sort --unique)
    mentioned=$(printf '%s\n' "${help}" | grep --only-matching -- '--[a-z-]*' | sort --unique)

    while IFS= read -r named; do
        [ -n "${named}" ] || continue
        printf '%s\n' "${parsed}" | grep --quiet --line-regexp --fixed-strings -- "${named}" ||
            fail "--help names a flag the probe does not parse: ${named}"
    done <<<"${mentioned}"
}
