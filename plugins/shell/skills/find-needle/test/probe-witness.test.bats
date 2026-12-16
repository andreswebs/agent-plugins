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
}

function witness() {
    probe probe-witness --no-user-table --format jsonl "${@}"
}

@test "probe-witness: the pycache entry beside the module is a high-confidence import" {
    run --separate-stderr witness "${HAYSTACK}/wip/app.py"
    assert_success

    local -r records="${output}"
    local count
    count=$(printf '%s\n' "${records}" | jq --raw-output --slurp \
        '[.[] | select(.type == "inference")] | length')
    assert_equal "${count}" "1"

    local inference
    inference=$(printf '%s\n' "${records}" | jq --compact-output 'select(.type == "inference")')

    run jq --raw-output '.witness' <<<"${inference}"
    assert_output "${HAYSTACK}/wip/__pycache__/app.cpython-313.pyc"

    run jq --raw-output '.action' <<<"${inference}"
    assert_output "app.py was imported by CPython 313 on this machine"

    run jq --raw-output '.confidence' <<<"${inference}"
    assert_output "high"

    # the facts are named, not restated: probe-stat holds them
    run jq --raw-output '[.rests_on[] | .key] | join(",")' <<<"${inference}"
    assert_output "mtime,inode"

    run jq --raw-output 'first(.rests_on[] | select(.key == "mtime")) | .value' <<<"${inference}"
    assert_output --regexp '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
}

@test "probe-witness: this probe never emits a fact" {
    run --separate-stderr witness "${HAYSTACK}/wip/app.py"
    assert_success

    local facts
    facts=$(printf '%s\n' "${output}" | jq --raw-output --slurp \
        '[.[] | select(.type == "fact")] | length')
    assert_equal "${facts}" "0"
}

@test "probe-witness: a needle with nothing around it exits 1 and says how many rows were tried" {
    run --separate-stderr witness "${HAYSTACK}/notes/agent-introspection/SKILL.md"
    assert_failure 1

    local -r records="${output}"
    local types
    types=$(printf '%s\n' "${records}" | jq --raw-output --slurp '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack"

    local rows tried
    rows=$(printf '%s\n' "${records}" | jq --raw-output 'select(.type == "haystack") | .rows')
    tried=$(printf '%s\n' "${records}" | jq --raw-output 'select(.type == "haystack") | .globs_tried')
    [ "${rows}" -gt 0 ] || fail "the haystack claims no rows"
    assert_equal "${tried}" "${rows}"
}

@test "probe-witness: a home-relative row fires only when the needle is related to it" {
    # ~/.modal.toml says nothing about a note that has no connection to modal,
    # and offering it as an inference would fill register 2 with true
    # statements about unrelated tools
    run --separate-stderr witness "${HAYSTACK}/notes/agent-introspection/SKILL.md"
    assert_failure 1
    refute_output --partial "modal"

    if [ ! -f "${HOME}/.modal.toml" ]; then
        skip "no ~/.modal.toml on this machine"
    fi

    run --separate-stderr witness "${HAYSTACK}/notes/modal/.assets/app.py"
    assert_success
    assert_output --partial "service modal was authenticated to from this machine"
}

@test "probe-witness: no action claims a remote system received anything" {
    run --separate-stderr witness "${HAYSTACK}/notes/modal/.assets/app.py"

    local actions
    actions=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "inference") | .action')

    local forbidden
    for forbidden in "was deployed" "ran on" "was uploaded" "received"; do
        if printf '%s\n' "${actions}" | grep --quiet --ignore-case --fixed-strings "${forbidden}"; then
            fail "an action claims a remote effect: ${forbidden}"
        fi
    done
}

@test "probe-witness: a lockfile beside the needle dates a resolve" {
    printf 'version = 1\n' >"${HAYSTACK}/wip/uv.lock"

    run --separate-stderr witness "${HAYSTACK}/wip/app.py"
    assert_success

    local action
    action=$(printf '%s\n' "${output}" |
        jq --raw-output 'select(.type == "inference") | select(.witness | endswith("uv.lock")) | .action')
    [[ "${action}" == "a dependency resolve ran in this directory at "*"T"* ]] ||
        fail "the resolve inference carries no ISO date: ${action}"
}

@test "probe-witness: a user table adds a row and the inference cites that file" {
    local -r extra="${BATS_TEST_TMPDIR}/extra.tsv"
    printf 'glob\taction\tconfidence\tnotes\n' >"${extra}"
    printf '%s\n' "{stem}.log	{name} wrote a log beside itself	low	a fixture row" >>"${extra}"
    printf 'entries\n' >"${HAYSTACK}/wip/app.log"

    run --separate-stderr witness --table "${extra}" "${HAYSTACK}/wip/app.py"
    assert_success

    local inference
    inference=$(printf '%s\n' "${output}" |
        jq --compact-output 'select(.type == "inference") | select(.confidence == "low")')

    run jq --raw-output '.action' <<<"${inference}"
    assert_output "app.py wrote a log beside itself"

    # the line cited is the line in the file, header included, so it can be
    # opened at that line
    run jq --raw-output '.row' <<<"${inference}"
    assert_output "${extra}:2"
}

@test "probe-witness: a malformed table row is refused by file and line" {
    local -r broken="${BATS_TEST_TMPDIR}/broken.tsv"
    printf 'glob\taction\tconfidence\tnotes\n' >"${broken}"
    printf '%s\n' "only.three	columns here	high" >>"${broken}"

    run --separate-stderr witness --table "${broken}" "${HAYSTACK}/wip/app.py"
    assert_failure 64
    [[ "${stderr}" == *"${broken}:2"* ]] || fail "the refusal does not cite file and line: ${stderr}"
    [[ "${stderr}" == *"four tab-separated cells"* ]] || fail "the refusal does not say why: ${stderr}"
}

@test "probe-witness: a confidence outside the vocabulary is refused" {
    local -r broken="${BATS_TEST_TMPDIR}/certain.tsv"
    printf 'glob\taction\tconfidence\tnotes\n' >"${broken}"
    printf '%s\n' "{stem}.log	{name} definitely did it	certain	overclaiming" >>"${broken}"

    run --separate-stderr witness --table "${broken}" "${HAYSTACK}/wip/app.py"
    assert_failure 64
    [[ "${stderr}" == *"confidence must be one of high, medium, low"* ]] ||
        fail "the refusal does not name the vocabulary: ${stderr}"
}

@test "probe-witness: every bundled row has four cells and a confidence in the vocabulary" {
    local -r table="${SKILL_ROOT}/scripts/witnesses.tsv"

    run bash -c "head -1 '${table}'"
    assert_output "$(printf 'glob\taction\tconfidence\tnotes')"

    run bash -c "awk -F'\t' 'NR>1{print NF}' '${table}' | sort --unique"
    assert_output "4"

    run bash -c "awk -F'\t' 'NR>1{print \$3}' '${table}' | sort --unique | paste -sd, -"
    assert_output "high,medium"

    # every row explains what the witness is and why it implies the action
    run bash -c "awk -F'\t' 'NR>1 && length(\$4) < 40 {print NR}' '${table}'"
    assert_output ""
}

@test "probe-witness: the quarantine attribute names the application that wrote the file" {
    if ! command -v xattr >/dev/null 2>&1; then
        skip "no xattr on this machine"
    fi

    local -r downloaded="${HAYSTACK}/wip/downloaded.py"
    printf 'print(1)\n' >"${downloaded}"
    xattr -w com.apple.quarantine '0083;68b7a2c1;Firefox;' "${downloaded}"

    run --separate-stderr witness "${downloaded}"
    assert_success

    local action
    action=$(printf '%s\n' "${output}" |
        jq --raw-output 'select(.type == "inference") | select(.glob | startswith("xattr:")) | .action')
    assert_equal "${action}" "the file arrived from application Firefox, it was not written here"
}

@test "probe-witness: the text format leads with the confidence of each inference" {
    run bash -c "probe probe-witness --no-user-table --format text '${HAYSTACK}/wip/app.py' 2>/dev/null"
    assert_success
    assert_line --index 0 --regexp '^  high +app\.py was imported by CPython 313'
}

@test "probe-witness: the table says which rows carry the home-directory scoping rule" {
    local -r table="${SKILL_ROOT}/scripts/witnesses.tsv"

    local home_rows explained
    home_rows=$(awk -F'\t' 'NR > 1 && $1 ~ /^~\// {count++} END {print count + 0}' "${table}")
    explained=$(awk -F'\t' 'NR > 1 && $1 ~ /^~\// && $4 ~ /only fires when the needle is already related/ {count++} END {print count + 0}' "${table}")

    [ "${home_rows}" -gt 0 ] || fail "the table has no home-relative rows"
    assert_equal "${explained}" "${home_rows}"

    # and no row beside the needle claims the rule, which would be misleading
    local misplaced
    misplaced=$(awk -F'\t' 'NR > 1 && $1 !~ /^~\// && $4 ~ /only fires when the needle is already related/ {count++} END {print count + 0}' "${table}")
    assert_equal "${misplaced}" "0"
}
