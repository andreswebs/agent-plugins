# shellcheck shell=sh
# Assertions for plain POSIX sh test files. Sourced by a test, never executed.
#
#   assert_equal EXPECTED ACTUAL LABEL
#   assert_status EXPECTED_STATUS LABEL COMMAND [ARG...]
#   assert_success LABEL COMMAND [ARG...]
#   assert_failure LABEL COMMAND [ARG...]
#   test_summary
#
# A test file ends with test_summary, whose exit status becomes the file's.

TEST_COUNT=0
TEST_FAILED=0

test_pass() {
    TEST_COUNT=$((TEST_COUNT + 1))
    printf 'ok %s - %s\n' "${TEST_COUNT}" "${1}"
}

test_fail() {
    TEST_COUNT=$((TEST_COUNT + 1))
    TEST_FAILED=$((TEST_FAILED + 1))
    printf 'not ok %s - %s\n' "${TEST_COUNT}" "${1}"
    shift
    for _test_fail_line in "${@}"; do
        printf '#   %s\n' "${_test_fail_line}"
    done
}

assert_equal() {
    if [ "${1}" = "${2}" ]; then
        test_pass "${3}"
    else
        test_fail "${3}" "expected: ${1}" "actual:   ${2}"
    fi
}

# The command runs in a subshell so an exit, a cd, or an assignment inside the
# code under test cannot end or alter the test file.
assert_status() {
    _assert_status_expected="${1}"
    _assert_status_label="${2}"
    shift 2

    _assert_status_actual=0
    ("${@}") >/dev/null 2>&1 || _assert_status_actual="${?}"

    if [ "${_assert_status_actual}" -eq "${_assert_status_expected}" ]; then
        test_pass "${_assert_status_label}"
    else
        test_fail "${_assert_status_label}" \
            "expected status: ${_assert_status_expected}" \
            "actual status:   ${_assert_status_actual}"
    fi
}

assert_success() {
    _assert_success_label="${1}"
    shift
    assert_status 0 "${_assert_success_label}" "${@}"
}

assert_failure() {
    _assert_failure_label="${1}"
    shift

    if ("${@}") >/dev/null 2>&1; then
        test_fail "${_assert_failure_label}" "expected a non-zero status, got 0"
    else
        test_pass "${_assert_failure_label}"
    fi
}

test_summary() {
    printf '1..%s\n' "${TEST_COUNT}"
    if [ "${TEST_FAILED}" -ne 0 ]; then
        printf '%s of %s tests failed\n' "${TEST_FAILED}" "${TEST_COUNT}" >&2
        return 1
    fi
}
