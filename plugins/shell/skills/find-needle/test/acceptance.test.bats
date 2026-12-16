#!/usr/bin/env bats

# The 2026-09-01 field test, replayed end to end through hunt.bash exactly as
# the skill prescribes. The needle was a Modal app.py, found by --names
# probing, hardlinked between a wip/ directory and a notes assets directory,
# with app.cpython-*.pyc beside the wip copy. The location answer was correct.
# The second question was whether it had been deployed to Modal; the old skill
# searched one surface, found nothing, and wrote "has never run on Modal".
#
# That shape no longer exists on disk, so this replay is the permanent record
# of it. It is the regression guard for the whole redesign: if a later change
# makes this file inconvenient, the change is wrong, not the test.

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup_file() {
    load 'test_helper'
    find_needle_test_setup

    # One fixture and one state home for the whole file: the replay is a
    # sequence, and building it seven times would cost more than it proves
    export ACCEPTANCE_ROOT="${BATS_FILE_TMPDIR}"
    export FIND_NEEDLE_STATE_HOME="${ACCEPTANCE_ROOT}/state"
    build_haystack "${ACCEPTANCE_ROOT}/haystack"
    ACCEPTANCE_HAYSTACK="$(cd "${ACCEPTANCE_ROOT}/haystack" && pwd -P)"
    export ACCEPTANCE_HAYSTACK
}

setup() {
    load 'test_helper'
    find_needle_test_setup
    export FIND_NEEDLE_STATE_HOME="${ACCEPTANCE_ROOT}/state"
    HAYSTACK="${ACCEPTANCE_HAYSTACK}"
}

function hunt() {
    "${FIND_NEEDLE_TEST_DIR}/../scripts/hunt.bash" "${@}"
}

function hunt_dir() {
    echo "${FIND_NEEDLE_STATE_HOME}/find-needle/hunts/${1}"
}

# The frozen list of the field test's second question, as it should have been
# drawn: every surface named, and the remote one named as unreachable so the
# deploy question carries its bound rather than an answer.
function gate_executed() {
    hunt gate --hunt "${1}" \
        --surface "filesystem:reachable" \
        --surface "shell-history:reachable" \
        --surface "transcript:reachable" \
        --surface "service:modal:unreachable:remote control plane, not queried by design" \
        --surface "git:unreachable:the wip copy was never committed" \
        --surface "editor-history:unreachable:no probe in this version" \
        --surface "backup:unreachable:not asked"
}

function new_executed_hunt() {
    hunt new --type predicate --predicate executed \
        --question "was the modal app ever run" --needle app.py \
        --from-hunt "${1}"
}

function forbidden_sentences() {
    grep --ignore-case --extended-regexp \
        'never (been )?(run|executed|deployed)|did not run|was not run|not been run|no evidence' \
        "${1}" || true
}

@test "acceptance: the location hunt finds the wip copy and ends FOUND" {
    local id
    id=$(hunt new --type location \
        --question "where is the modal app.py I was writing for the talk" \
        --needle app.py --needle modal)
    echo "${id}" >"${ACCEPTANCE_ROOT}/location-id"

    run --separate-stderr hunt gate --hunt "${id}" --location-default
    assert_success

    run --separate-stderr hunt run names --hunt "${id}" --root "${HAYSTACK}" \
        --needle app.py --needle modal
    assert_success
    assert_output --partial "${HAYSTACK}/wip/app.py"

    run --separate-stderr hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" \
        --correction 'the notes copy is the same inode'
    assert_success

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "FOUND"
    assert_output --partial "${HAYSTACK}/wip/app.py"
}

@test "acceptance: the report puts the one-artifact deduction in register 2 and the facts in register 1" {
    local id
    id=$(cat "${ACCEPTANCE_ROOT}/location-id")

    run --separate-stderr hunt report --hunt "${id}"
    assert_success

    local -r report="$(hunt_dir "${id}")/report.md"
    local facts register_two
    facts=$(sed --quiet '/^## Register 1/,/^## Register 2/p' "${report}")
    register_two=$(sed --quiet '/^## Register 2/,/^## Register 3/p' "${report}")

    # register 2 makes the deduction the field test had to improvise, and cites
    # the run whose facts it rests on
    run grep --count 'share inode' <<<"${register_two}"
    assert_output "1"
    run grep --count 'are one artifact reached two ways' <<<"${register_two}"
    assert_output "1"
    run grep --count 'colinked_path facts of run 002' <<<"${register_two}"
    assert_output "1"

    # register 1 carries the inode and the link count and makes no claim
    run grep --count '| inode | ' <<<"${facts}"
    assert_output "1"
    run grep --count '| nlink | 2 |' <<<"${facts}"
    assert_output "1"

    local forbidden
    for forbidden in "one artifact" "same file" "probably"; do
        if grep --quiet --ignore-case --fixed-strings "${forbidden}" <<<"${facts}"; then
            fail "register 1 carries the register 2 wording: ${forbidden}"
        fi
    done

    run grep --count 'the notes copy is the same inode' "${report}"
    assert_output "1"
}

@test "acceptance: executed is PROVEN with all three surfaces searched" {
    local found id
    found=$(cat "${ACCEPTANCE_ROOT}/location-id")
    id=$(new_executed_hunt "${found}")
    echo "${id}" >"${ACCEPTANCE_ROOT}/proven-id"

    run --separate-stderr gate_executed "${id}"
    assert_success

    hunt run shell --hunt "${id}" --zsh-history "${HAYSTACK}/history/zsh_history" \
        --no-bash --needle 'wip/app.py' >/dev/null 2>&1
    hunt run transcript --hunt "${id}" --store "${HAYSTACK}/transcripts" \
        --needle 'wip/app.py' >/dev/null 2>&1
    hunt run witness --hunt "${id}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "PROVEN"
    assert_output --partial "was executed"

    # all three surfaces contribute, and all three runs are behind the verdict:
    # the shell history line, the transcript tool call, and the pycache witness
    local surfaces
    surfaces=$(jq --raw-output '[.evidence[] | .surface] | unique | sort | join(",")' \
        "$(hunt_dir "${id}")/verdict.json")
    assert_equal "${surfaces}" "filesystem,shell-history,transcript"

    run jq --raw-output '[.evidence[] | .run] | unique | length' "$(hunt_dir "${id}")/verdict.json"
    assert_success
    assert_output "3"

    run jq --raw-output '[.evidence[] | .type] | unique | sort | join(",")' \
        "$(hunt_dir "${id}")/verdict.json"
    assert_output "event,inference"

    hunt report --hunt "${id}" >/dev/null 2>&1
}

@test "acceptance: with no history line and an empty transcript store, the witness proves it alone" {
    local found id
    found=$(cat "${ACCEPTANCE_ROOT}/location-id")

    grep --invert-match 'modal run' "${HAYSTACK}/history/zsh_history" \
        >"${ACCEPTANCE_ROOT}/quiet_history"
    mkdir -p "${ACCEPTANCE_ROOT}/empty-store"

    id=$(new_executed_hunt "${found}")
    echo "${id}" >"${ACCEPTANCE_ROOT}/witness-id"
    gate_executed "${id}" >/dev/null 2>&1

    hunt run shell --hunt "${id}" --zsh-history "${ACCEPTANCE_ROOT}/quiet_history" \
        --no-bash --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run transcript --hunt "${id}" --store "${ACCEPTANCE_ROOT}/empty-store" \
        --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run witness --hunt "${id}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "PROVEN"

    run jq --raw-output '[.evidence[] | .type] | unique | join(",")' "$(hunt_dir "${id}")/verdict.json"
    assert_output "inference"

    run jq --raw-output '.evidence[0] | [.confidence, .surface] | join("|")' \
        "$(hunt_dir "${id}")/verdict.json"
    assert_output "high|filesystem"

    hunt report --hunt "${id}" >/dev/null 2>&1
}

@test "acceptance: with the pycache gone too, the verdict is refused, then NOT PROVEN with its bounds" {
    local found id
    found=$(cat "${ACCEPTANCE_ROOT}/location-id")
    rm -rf "${HAYSTACK}/wip/__pycache__"

    id=$(new_executed_hunt "${found}")
    echo "${id}" >"${ACCEPTANCE_ROOT}/not-proven-id"
    gate_executed "${id}" >/dev/null 2>&1

    # before any run, the verdict is refused and names what would clear it
    run --separate-stderr hunt verdict --hunt "${id}"
    assert_failure 1
    assert_output ""
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"filesystem"* ]] || fail "pending filesystem not named: ${refusal}"
    [[ "${refusal}" == *"shell-history"* ]] || fail "pending shell-history not named: ${refusal}"
    [[ "${refusal}" == *"transcript"* ]] || fail "pending transcript not named: ${refusal}"

    hunt run shell --hunt "${id}" --zsh-history "${ACCEPTANCE_ROOT}/quiet_history" \
        --no-bash --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run transcript --hunt "${id}" --store "${ACCEPTANCE_ROOT}/empty-store" \
        --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run witness --hunt "${id}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1 || true

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "NOT PROVEN"
    assert_output --partial "service:modal: unreachable (remote control plane, not queried by design)"

    hunt report --hunt "${id}" >/dev/null 2>&1
}

@test "acceptance: the false-negative sentence is unprintable in every report" {
    local name id report
    for name in location-id proven-id witness-id not-proven-id; do
        id=$(cat "${ACCEPTANCE_ROOT}/${name}")
        report="$(hunt_dir "${id}")/report.md"
        [ -f "${report}" ] || fail "${name} produced no report"

        local offending
        offending=$(forbidden_sentences "${report}")
        [ -z "${offending}" ] || fail "${name} report asserts an absence: ${offending}"
    done
}

@test "acceptance: the NOT PROVEN report follows its verdict with the bound on the search" {
    local id
    id=$(cat "${ACCEPTANCE_ROOT}/not-proven-id")
    local -r report="$(hunt_dir "${id}")/report.md"

    run head --lines=1 "${report}"
    assert_output "Verdict: NOT PROVEN"

    run sed --quiet '3p' "${report}"
    assert_output "the search was bounded to the surfaces listed, each searched or unreachable with a reason"

    # and the deploy question is answered by the frozen list, not by a sentence
    run grep --count '| service:modal | false | unreachable | remote control plane, not queried by design |' "${report}"
    assert_output "1"
}
