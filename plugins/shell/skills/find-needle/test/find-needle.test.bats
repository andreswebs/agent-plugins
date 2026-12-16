#!/usr/bin/env bats

# Step zero: the guess, and the seam that turns its outcome into a record.
# The properties worth pinning are the ones the design rests on: a hint
# reorders and never excludes, a guess writes no hunt state of its own, and
# adopting one marks no surface searched.

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup() {
    load 'test_helper'
    find_needle_test_setup

    HAYSTACK="${BATS_TEST_TMPDIR}/haystack"
    mkdir -p "${HAYSTACK}/notes" "${HAYSTACK}/other"
    printf 'migration rollback postgres\n' >"${HAYSTACK}/notes/plan.md"
    printf 'migration rollback postgres\n' >"${HAYSTACK}/other/plan.md"

    STATE="${BATS_TEST_TMPDIR}/state"
    export FIND_NEEDLE_STATE_HOME="${STATE}"

    FIND_NEEDLE="${SKILL_ROOT}/scripts/find-needle.bash"
    HUNT="${SKILL_ROOT}/scripts/hunt.bash"
}

@test "find-needle: a hit prints the ranked table and the adopt line that records it" {
    run --separate-stderr "${FIND_NEEDLE}" --root "${HAYSTACK}" --all \
        migration rollback
    assert_success
    assert_output --partial "RANK"
    assert_output --partial "notes/plan.md"

    [[ "${stderr}" == *"hunt.bash adopt"* ]] || fail "no adopt line was printed"
    [[ "${stderr}" == *"--found"* ]] || fail "a hit did not offer --found"
    [[ "${stderr}" == *"guess, not a search"* ]] || fail "the guess was not named as one"
}

@test "find-needle: a miss exits 1 and offers to record what the guess refuted" {
    run --separate-stderr "${FIND_NEEDLE}" --root "${HAYSTACK}" --all nothinghere
    assert_failure 1

    [[ "${stderr}" == *"--refuted"* ]] || fail "a miss did not offer --refuted"
    [[ "${stderr}" != *"--found"* ]] || fail "a miss offered --found"
}

@test "find-needle: --near reorders the table and never shrinks it" {
    run "${FIND_NEEDLE}" --root "${HAYSTACK}" --all --top 0 --lines 0 \
        --near "${HAYSTACK}/other" migration rollback
    assert_success

    # both files survive the hint, and the hinted one leads
    assert_output --partial "other/plan.md"
    assert_output --partial "notes/plan.md"

    local first
    first=$(grep --extended-regexp '^ +1 ' <<<"${output}" | head --lines=1)
    [[ "${first}" == *"other/plan.md"* ]] ||
        fail "the hinted file did not take rank 1: ${first}"
}

@test "find-needle: a hint that names nothing is dropped out loud, not silently" {
    run --separate-stderr "${FIND_NEEDLE}" --root "${HAYSTACK}" --all \
        --near "${HAYSTACK}/nowhere" migration
    assert_success
    [[ "${stderr}" == *"--near names no readable directory"* ]] ||
        fail "a dead hint was applied silently"
}

@test "find-needle: a wrong hint still leaves the needle in the table" {
    run "${FIND_NEEDLE}" --root "${HAYSTACK}" --all --lines 0 \
        --near "${HAYSTACK}/other" postgres
    assert_success
    # the hint favours the wrong copy, and the other one is still reported
    assert_output --partial "notes/plan.md"
}

@test "find-needle: the guess writes no hunt state of its own" {
    run "${FIND_NEEDLE}" --root "${HAYSTACK}" --all migration
    assert_success
    [ ! -d "${STATE}/find-needle/hunts" ] ||
        fail "step zero created hunt state; it is outside the machine by construction"
}

@test "find-needle: it runs with FIND_NEEDLE_HUNT set, because it clears it for the probe" {
    # with the variable honoured, probe-content would refuse to default its
    # haystack, and the naive command would stop working inside a hunt shell
    run env "FIND_NEEDLE_HUNT=abc" "${FIND_NEEDLE}" --root "${HAYSTACK}" --all migration
    assert_success
    assert_output --partial "RANK"
}

@test "find-needle: --names drops the flags the name probe does not take, and says so" {
    run --separate-stderr "${FIND_NEEDLE}" --names --root "${HAYSTACK}" \
        --ext md --near "${HAYSTACK}/notes" plan
    assert_success
    [[ "${stderr}" == *"ignoring --ext"* ]] || fail "--ext was not reported as dropped"
    [[ "${stderr}" == *"ignoring --near"* ]] || fail "--near was not reported as dropped"
}

@test "find-needle: an unknown option fails rather than being forwarded" {
    run "${FIND_NEEDLE}" --root "${HAYSTACK}" --not-a-flag migration
    assert_failure 64
    assert_output --partial "unknown option"
}

@test "find-needle: --no-promote omits the adopt line" {
    run --separate-stderr "${FIND_NEEDLE}" --root "${HAYSTACK}" --all \
        --no-promote migration
    assert_success
    [[ "${stderr}" != *"hunt.bash adopt"* ]] || fail "the adopt line survived --no-promote"
}

@test "hunt adopt: a hit becomes a confirmed hypothesis and marks no surface searched" {
    local id
    id=$("${HUNT}" adopt --found "${HAYSTACK}/notes/plan.md" \
        --needle migration --question "where is the migration plan" 2>/dev/null)
    [ -n "${id}" ] || fail "adopt printed no hunt id"

    local -r dir="${STATE}/find-needle/hunts/${id}"
    [ -f "${dir}/hypotheses.jsonl" ] || fail "no hypothesis was recorded"
    run jq --raw-output '.status' "${dir}/hypotheses.jsonl"
    assert_output "confirmed"

    run jq --raw-output '.kind' "${dir}/journal.jsonl"
    assert_output "observation"

    # the invariant the whole seam turns on
    [ ! -f "${dir}/surfaces.json" ] ||
        fail "adopt froze a surface list; a guess bounds nothing"
    [ -z "$(ls -A "${dir}/runs")" ] ||
        fail "adopt recorded a run; a guess run outside the hunt did not happen"
}

@test "hunt adopt: a miss becomes a refuted hypothesis carrying the ground it covered" {
    local id
    id=$("${HUNT}" adopt --refuted "not under notes as md" \
        --needle migration --question "where is it" 2>/dev/null)

    local -r dir="${STATE}/find-needle/hunts/${id}"
    run jq --raw-output '.status' "${dir}/hypotheses.jsonl"
    assert_output "refuted"
    run jq --raw-output '.claim' "${dir}/hypotheses.jsonl"
    assert_output "not under notes as md"

    # a refuted claim still needs the test that would overturn it
    run jq --raw-output '.test | length > 0' "${dir}/hypotheses.jsonl"
    assert_output "true"
}

@test "hunt adopt: the two outcomes are alternatives, and one of them is required" {
    run "${HUNT}" adopt --found "${HAYSTACK}/notes/plan.md" --refuted "x" \
        --needle migration --question "q"
    assert_failure 64
    assert_output --partial "alternatives"

    run "${HUNT}" adopt --needle migration --question "q"
    assert_failure 64
    assert_output --partial "outcome of the guess"
}

@test "hunt adopt: a found path that does not exist is refused" {
    run "${HUNT}" adopt --found "${HAYSTACK}/nowhere.md" \
        --needle migration --question "q"
    assert_failure 64
    assert_output --partial "no readable path"
}

@test "hunt adopt: an adopted hit still reaches FOUND through the gate and confirm" {
    local id
    id=$("${HUNT}" adopt --found "${HAYSTACK}/notes/plan.md" \
        --needle migration --question "where is the migration plan" 2>/dev/null)

    run "${HUNT}" gate --hunt "${id}" --location-default
    assert_success

    run "${HUNT}" confirm --hunt "${id}" "${HAYSTACK}/notes/plan.md" \
        --correction "it was never under other/"
    assert_success

    # a positive needs no exhausted surface list: it is the negative that does
    run "${HUNT}" verdict --hunt "${id}"
    assert_success
    assert_output --partial "FOUND"
}
