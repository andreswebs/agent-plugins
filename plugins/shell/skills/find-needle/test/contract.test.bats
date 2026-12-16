#!/usr/bin/env bats

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup_file() {
    load 'test_helper'
    find_needle_test_setup
}

# Every line must be an object carrying the four common fields, which is the
# only part of the contract every consumer depends on.
function assert_contract_jsonl() {
    local -r text="${1}"
    [ -n "${text}" ] || fail "no records on stdout"

    local line
    while IFS= read -r line; do
        [ -n "${line}" ] || continue

        if ! printf '%s' "${line}" | jq --exit-status 'type == "object"' >/dev/null 2>&1; then
            fail "line is not a JSON object: ${line}"
        fi

        local key
        for key in type probe surface ts; do
            if ! printf '%s' "${line}" |
                jq --exit-status --arg k "${key}" '.[$k] | type == "string" and length > 0' >/dev/null 2>&1; then
                fail "record missing '${key}': ${line}"
            fi
        done
    done <<<"${text}"
}

@test "contract: a probe that finds something exits 0 with well-formed JSONL" {
    run contract_probe --behave hits --needle x --format jsonl
    assert_success
    assert_contract_jsonl "${output}"
    assert_output --partial '"type":"haystack"'
    assert_output --partial '"type":"hit"'
}

@test "contract: a searched surface that held nothing exits 1 with the haystack alone" {
    run contract_probe --behave nothing --needle x --format jsonl
    assert_failure 1
    assert_contract_jsonl "${output}"

    local types
    types=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[inputs] | [.type] | unique | join(",")' 2>/dev/null || printf '%s\n' "${output}" | jq --slurp --raw-output '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack"

    local count
    count=$(printf '%s\n' "${output}" | grep --count '' || true)
    assert_equal "${count}" "1"
}

@test "contract: an unreachable surface exits 2 and says why" {
    run contract_probe --behave unreachable --needle x --format jsonl
    assert_failure 2
    assert_contract_jsonl "${output}"

    local haystacks
    haystacks=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .type' | grep --count '' || true)
    assert_equal "${haystacks}" "1"

    run --separate-stderr contract_probe --behave unreachable --format jsonl
    local reason
    reason=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "reason") | .reason')
    [ -n "${reason}" ] || fail "the reason record carries no reason"
}

@test "contract: an internal failure exits 70 and names the probe on stderr" {
    run --separate-stderr contract_probe --behave crash --format jsonl
    assert_failure 70
    [[ "${stderr}" == *"probe-contract"* ]] || fail "stderr does not name the probe: ${stderr}"
}

@test "contract: an unknown option exits 64 with usage, and --help exits 0 with a clean stdout" {
    run --separate-stderr contract_probe --bogus
    assert_failure 64
    [[ "${stderr}" == *"unknown option '--bogus'"* ]] || fail "stderr does not reject the option: ${stderr}"
    [[ "${stderr}" == *"--behave"* ]] || fail "stderr carries no usage: ${stderr}"

    run --separate-stderr contract_probe --help
    assert_success
    assert_output ""
    [[ "${stderr}" == *"probe-contract"* ]] || fail "usage did not go to stderr: ${stderr}"
}

@test "contract: FIND_NEEDLE_HUNT chooses jsonl, its absence chooses text, --format wins over both" {
    FIND_NEEDLE_HUNT=abc run contract_probe --behave hits
    assert_success
    assert_output --partial '"type":"haystack"'

    run contract_probe --behave hits
    assert_success
    refute_output --partial '"type":"haystack"'
    assert_output --partial "haystack"

    FIND_NEEDLE_HUNT=abc run contract_probe --behave hits --format jsonl
    assert_output --partial '"type":"haystack"'

    run contract_probe --behave hits --format jsonl
    assert_output --partial '"type":"haystack"'

    FIND_NEEDLE_HUNT=abc run contract_probe --behave hits --format text
    refute_output --partial '"type":"haystack"'
}

@test "contract: a missing dependency exits 70 listing every gap in one message" {
    local empty="${BATS_TEST_TMPDIR}/empty-bin"
    mkdir -p "${empty}"

    PATH="${empty}:/usr/bin:/bin" run --separate-stderr contract_probe --behave hits --format jsonl
    assert_failure 70
    [[ "${stderr}" == *"fd"* ]] || fail "stderr does not name fd: ${stderr}"
    [[ "${stderr}" == *"rg"* ]] || fail "stderr does not name rg: ${stderr}"
}

@test "contract: a needle carrying a quote and a backslash survives byte-exact" {
    local -r awkward='say "hi" \ then C:\path'

    run contract_probe --behave hits --needle "${awkward}" --format jsonl
    assert_success

    local stored
    stored=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .needles[0]')
    assert_equal "${stored}" "${awkward}"
}

@test "contract: a probe run from an unrelated directory still resolves its jq library" {
    cd "${BATS_TEST_TMPDIR}"

    run contract_probe --behave paths --format jsonl
    assert_success

    local resolved
    resolved=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "fact") | select(.key == "jq_lib_dir") | .value')
    assert_equal "${resolved}" "${SKILL_ROOT}/scripts/jq"
    [ -d "${resolved}" ] || fail "the jq library directory does not exist: ${resolved}"
}

@test "contract: too old a jq is reported alongside every other gap" {
    local bin="${BATS_TEST_TMPDIR}/old-jq-bin"
    mkdir -p "${bin}"
    printf '#!/bin/sh\nprintf "jq-1.6\\n"\n' >"${bin}/jq"
    chmod +x "${bin}/jq"

    PATH="${bin}:/usr/bin:/bin" run --separate-stderr contract_probe --behave hits --format jsonl
    assert_failure 70
    [[ "${stderr}" == *"jq 1.7 or newer required, found 1.6"* ]] || fail "stderr does not reject jq 1.6: ${stderr}"
    [[ "${stderr}" == *"fd"* ]] || fail "the jq gap displaced the fd gap: ${stderr}"
}
