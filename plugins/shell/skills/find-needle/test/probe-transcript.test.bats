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
    STORE="${HAYSTACK}/transcripts"
}

function transcripts() {
    probe probe-transcript --store "${STORE}" --format jsonl "${@}"
}

function event_field() {
    local -r field="${1}"
    jq --raw-output --arg f "${field}" 'select(.type == "event") | .[$f] | tostring'
}

function orienteering_field() {
    local -r field="${1}"
    jq --raw-output --arg f "${field}" 'select(.type == "orienteering") | .[$f] | tostring'
}

@test "probe-transcript: a Bash tool call in a session transcript becomes an event" {
    run --separate-stderr transcripts --needle 'modal run'
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | event_field tool)" "Bash"
    assert_equal "$(printf '%s\n' "${records}" | event_field field)" "command"
    assert_equal "$(printf '%s\n' "${records}" | event_field is_subagent)" "false"
    assert_equal "$(printf '%s\n' "${records}" | event_field input)" "modal run wip/app.py"
}

@test "probe-transcript: a Write in a subagent transcript is found and marked as one" {
    run --separate-stderr transcripts --needle agent-introspection
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | event_field tool)" "Write"
    assert_equal "$(printf '%s\n' "${records}" | event_field field)" "file_path"
    assert_equal "$(printf '%s\n' "${records}" | event_field is_subagent)" "true"

    local file
    file=$(printf '%s\n' "${records}" | event_field file)
    [[ "${file}" == */subagents/* ]] || fail "the event does not come from a subagent file: ${file}"
}

@test "probe-transcript: the orienteering record counts both file kinds and neither neighbour" {
    run --separate-stderr transcripts --needle 'modal run'
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field session_files)" "1"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field subagent_files)" "1"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field harness)" "claude-code"
    assert_equal "$(printf '%s\n' "${records}" | orienteering_field ts_from)" "file mtime"

    local bytes
    bytes=$(printf '%s\n' "${records}" | orienteering_field bytes)
    [ "${bytes}" -gt 0 ] || fail "the store reports ${bytes} bytes"

    # memory/MEMORY.md and sessions-index.json sit beside the transcripts
    [ -f "${STORE}/sessions-index.json" ] || fail "the fixture lost its index"
    [ -d "${STORE}/${FIXTURE_SLUG}/memory" ] || fail "the fixture lost its memory directory"
}

@test "probe-transcript: every event carries the session, cwd and timestamp of its turn" {
    run --separate-stderr transcripts --needle 'modal run'
    assert_success

    local -r records="${output}"
    assert_equal "$(printf '%s\n' "${records}" | event_field session_id)" "${FIXTURE_SESSION}"
    assert_equal "$(printf '%s\n' "${records}" | event_field when)" "2026-09-01T09:00:05Z"

    local cwd
    cwd=$(printf '%s\n' "${records}" | event_field cwd)
    [ "${cwd}" != "null" ] || fail "the event carries no cwd"
    [[ "${cwd}" == *"projects/alpha" ]] || fail "the cwd is not the one from the user record: ${cwd}"
}

@test "probe-transcript: a needle only in prose is a mention, not an event" {
    local -r store="${BATS_TEST_TMPDIR}/prose"
    mkdir -p "${store}/-slug"
    jq --null-input --compact-output \
        '{type: "user", sessionId: "s", cwd: "/w", timestamp: "2026-09-01T09:00:00Z", message: {role: "user", content: "hello"}}' \
        >"${store}/-slug/session.jsonl"
    jq --null-input --compact-output \
        '{type: "assistant", timestamp: "2026-09-01T09:00:01Z", message: {role: "assistant", content: [{type: "text", text: "I think wip/app.py was deployed"}]}}' \
        >>"${store}/-slug/session.jsonl"

    run --separate-stderr probe probe-transcript --store "${store}" --format jsonl --needle 'wip/app.py'
    assert_failure 1

    local types
    types=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack,orienteering"
}

@test "probe-transcript: --project restricts the store, and an unknown slug finds nothing" {
    run --separate-stderr transcripts --project "${FIXTURE_SLUG}" --needle 'modal run'
    assert_success

    run --separate-stderr transcripts --project no-such-project --needle 'modal run'
    assert_failure 1

    local files
    files=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .files')
    assert_equal "${files}" "0"
}

@test "probe-transcript: the time bounds filter on the record timestamps" {
    run --separate-stderr transcripts --newer 2026-09-02 --needle 'modal run'
    assert_failure 1

    run --separate-stderr transcripts --newer 2026-08-01 --needle 'modal run'
    assert_success

    run --separate-stderr transcripts --older 2026-08-01 --needle 'modal run'
    assert_failure 1

    run --separate-stderr transcripts --newer notaduration --needle 'modal run'
    assert_failure 64
    [[ "${stderr}" == *"not a valid date or duration"* ]] || fail "no typo message: ${stderr}"
}

@test "probe-transcript: a store that does not exist is unreachable, with a reason" {
    run --separate-stderr probe probe-transcript --store "${HAYSTACK}/no-such-store" \
        --format jsonl --needle modal
    assert_failure 2

    local reason
    reason=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "reason") | .reason')
    [[ "${reason}" == *"no-such-store"* ]] || fail "the reason omits the path: ${reason}"
}

@test "probe-transcript: a malformed line is counted, not fatal" {
    printf 'this is not json\n' >>"${STORE}/${FIXTURE_SLUG}/${FIXTURE_SESSION}.jsonl"
    printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"modal run wip/app.py --detach"}}]}}\n' \
        >>"${STORE}/${FIXTURE_SLUG}/${FIXTURE_SESSION}.jsonl"

    run --separate-stderr transcripts --needle 'modal run'
    assert_success

    local count malformed
    count=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[.[] | select(.type == "event")] | length')
    malformed=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .malformed_lines')

    assert_equal "${count}" "2"
    assert_equal "${malformed}" "1"
}

@test "probe-transcript: an input over the limit is truncated and says so" {
    local -r store="${BATS_TEST_TMPDIR}/big"
    mkdir -p "${store}/-slug"

    local padding
    padding=$(printf 'x%.0s' $(seq 1 2500))
    jq --null-input --compact-output --arg pad "${padding}" \
        '{type: "assistant", timestamp: "2026-09-01T09:00:01Z", message: {role: "assistant", content: [{type: "tool_use", name: "Bash", input: {command: ("modal run " + $pad)}}]}}' \
        >"${store}/-slug/session.jsonl"

    run --separate-stderr probe probe-transcript --store "${store}" --format jsonl --needle 'modal run'
    assert_success

    assert_equal "$(printf '%s\n' "${output}" | event_field truncated)" "true"

    local length
    length=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "event") | .input | length')
    assert_equal "${length}" "2000"
}

@test "probe-transcript: the text format leads with orienteering and puts newest events first" {
    printf '{"type":"user","sessionId":"s2","cwd":"/w","timestamp":"2026-09-02T10:00:00Z","message":{"role":"user","content":"again"}}\n' \
        >>"${STORE}/${FIXTURE_SLUG}/${FIXTURE_SESSION}.jsonl"
    printf '{"type":"assistant","timestamp":"2026-09-02T10:00:01Z","message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"modal run wip/app.py --detach"}}]}}\n' \
        >>"${STORE}/${FIXTURE_SLUG}/${FIXTURE_SESSION}.jsonl"

    run bash -c "probe probe-transcript --store '${STORE}' --format text --needle 'modal run' 2>/dev/null"
    assert_success
    assert_line --index 0 "what transcript can testify to:"

    local first_event second_event
    first_event=$(printf '%s\n' "${output}" | grep --extended-regexp '^  20[0-9]{2}-' | head --lines=1)
    second_event=$(printf '%s\n' "${output}" | grep --extended-regexp '^  20[0-9]{2}-' | tail --lines=1)

    [[ "${first_event}" == *"2026-09-02"* ]] || fail "the newest event is not first: ${first_event}"
    [[ "${second_event}" == *"2026-09-01"* ]] || fail "the oldest event is not last: ${second_event}"
    [[ "${first_event}" == *"Bash.command"* ]] || fail "the event line names no tool: ${first_event}"
}
