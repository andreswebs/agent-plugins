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

function stats() {
    probe probe-stat --root "${HAYSTACK}" --format jsonl "${@}"
}

function fact_value() {
    local -r key="${1}"
    jq --raw-output --arg k "${key}" 'select(.type == "fact") | select(.key == $k) | .value'
}

@test "probe-stat: the hardlink pair reports its inode and a link count of two" {
    run --separate-stderr stats "${HAYSTACK}/wip/app.py"
    assert_success

    local inode nlink
    inode=$(printf '%s\n' "${output}" | fact_value inode)
    nlink=$(printf '%s\n' "${output}" | fact_value nlink)

    [ -n "${inode}" ] || fail "no inode fact"
    assert_equal "${nlink}" "2"
}

@test "probe-stat: each half of the pair names the other as a co-linked path" {
    local -r a="${HAYSTACK}/wip/app.py"
    local -r b="${HAYSTACK}/notes/modal/.assets/app.py"

    run --separate-stderr stats "${a}"
    assert_success
    local siblings
    siblings=$(printf '%s\n' "${output}" | fact_value colinked_path)
    assert_equal "${siblings}" "${b}"

    run --separate-stderr stats "${b}"
    assert_success
    siblings=$(printf '%s\n' "${output}" | fact_value colinked_path)
    assert_equal "${siblings}" "${a}"
}

@test "probe-stat: no record ever says the two paths are the same file" {
    run --separate-stderr stats "${HAYSTACK}/wip/app.py"
    assert_success

    local forbidden
    for forbidden in "same file" "one artifact" "identical" "duplicate of"; do
        if printf '%s\n' "${output}" | grep --quiet --ignore-case --fixed-strings "${forbidden}"; then
            fail "a fact record asserts an inference: ${forbidden}"
        fi
    done
}

@test "probe-stat: a live symlink and a dangling one both report their target" {
    run --separate-stderr stats "${HAYSTACK}/links/to-needle.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact_value kind)" "symlink"
    assert_equal "$(printf '%s\n' "${output}" | fact_value symlink_target)" "../notes/agent-introspection/SKILL.md"
    run --separate-stderr stats "${HAYSTACK}/links/to-needle.md"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.key == "symlink_target") | .target_exists')" "true"

    run --separate-stderr stats "${HAYSTACK}/links/dangling.md"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact_value kind)" "symlink"
    assert_equal "$(printf '%s\n' "${output}" | fact_value symlink_target)" "./nowhere.md"
    run --separate-stderr stats "${HAYSTACK}/links/dangling.md"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.key == "symlink_target") | .target_exists')" "false"
}

@test "probe-stat: a file with one link reports no co-linked path" {
    run --separate-stderr stats "${HAYSTACK}/notes/agent-introspection/SKILL.md"
    assert_success

    assert_equal "$(printf '%s\n' "${output}" | fact_value nlink)" "1"
    assert_equal "$(printf '%s\n' "${output}" | fact_value colinked_path)" ""
}

@test "probe-stat: an extended attribute becomes its own fact, and its absence is recorded" {
    local -r file="${HAYSTACK}/notes/agent-introspection/SKILL.md"

    if command -v xattr >/dev/null 2>&1; then
        xattr -w user.test hello "${file}"
    elif command -v setfattr >/dev/null 2>&1; then
        setfattr -n user.test -v hello "${file}"
    else
        skip "no xattr tool on this machine"
    fi

    run --separate-stderr stats "${file}"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact_value "xattr:user.test")" "hello"

    run --separate-stderr stats "${file}"
    local tool
    tool=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .xattr_tool')
    [ "${tool}" != "null" ] || fail "the haystack record claims no xattr tool"
}

@test "probe-stat: the BSD dialect gives the same answers, and no dialect exits 70" {
    [ -x /usr/bin/stat ] || skip "no BSD stat on this machine"

    local bsd="${BATS_TEST_TMPDIR}/bsd-bin"
    mkdir -p "${bsd}"
    ln -s "$(command -v jq)" "${bsd}/jq"
    # /bin/bash is 3.2 on macOS and the preflight rightly rejects it, so the
    # shim directory has to carry the bash the suite is running under
    ln -s "${BASH}" "${bsd}/bash"

    # `env` rather than a PATH prefix on a function call: bash leaves such an
    # assignment in place after the function returns, which breaks the rest of
    # the test rather than just the command
    local -r probe_path="${SKILL_ROOT}/scripts/probe-stat.bash"

    run --separate-stderr env "PATH=${bsd}:/usr/bin:/bin" \
        "${probe_path}" --root "${HAYSTACK}" --format jsonl "${HAYSTACK}/wip/app.py"
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | fact_value nlink)" "2"
    assert_equal "$(printf '%s\n' "${output}" | fact_value kind)" "file"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .stat_dialect')" "bsd"

    local siblings
    siblings=$(printf '%s\n' "${output}" | fact_value colinked_path)
    assert_equal "${siblings}" "${HAYSTACK}/notes/modal/.assets/app.py"

    # a stat that answers neither dialect, with the rest of the tools intact:
    # stripping PATH down to nothing would fail on dirname instead and prove
    # nothing about the dialect detection
    local broken="${BATS_TEST_TMPDIR}/broken-stat"
    mkdir -p "${broken}"
    ln -s "$(command -v jq)" "${broken}/jq"
    ln -s "${BASH}" "${broken}/bash"
    printf '#!/bin/sh\nexit 1\n' >"${broken}/stat"
    chmod +x "${broken}/stat"

    run --separate-stderr env "PATH=${broken}:/usr/bin:/bin" \
        "${probe_path}" --root "${HAYSTACK}" --format jsonl "${HAYSTACK}/wip/app.py"
    assert_failure 70
    [[ "${stderr}" == *"stat"* ]] || fail "stderr does not name stat: ${stderr}"
}

@test "probe-stat: a missing path exits 1 alone and is a reason record beside a real one" {
    run --separate-stderr stats "${HAYSTACK}/nowhere/at/all.md"
    assert_failure 1
    local types
    types=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack,reason"

    run --separate-stderr stats "${HAYSTACK}/nowhere/at/all.md" "${HAYSTACK}/wip/app.py"
    assert_success
    assert_output --partial '"type":"reason"'
    assert_equal "$(printf '%s\n' "${output}" | fact_value nlink)" "2"
}

@test "probe-stat: the text format prints one block per path with key: value lines" {
    run bash -c "probe probe-stat --root '${HAYSTACK}' --format text '${HAYSTACK}/wip/app.py' 2>/dev/null"
    assert_success
    assert_line --index 0 "${HAYSTACK}/wip/app.py"
    assert_output --partial "  nlink: 2"
    assert_output --partial "  kind: file"
    refute_output --partial '"type"'
}

@test "probe-stat: a directory reports no co-linked path, whatever its link count" {
    # a directory's link count is its subdirectory count, not hardlinking, and
    # the azure field test saw a directory reported as its own sibling
    ln -s "${HAYSTACK}" "${BATS_TEST_TMPDIR}/alias"
    run --separate-stderr stats "${BATS_TEST_TMPDIR}/alias/notes"
    assert_success

    assert_equal "$(printf '%s\n' "${output}" | fact_value kind)" "dir"
    assert_equal "$(printf '%s\n' "${output}" | fact_value colinked_path)" ""
}

@test "probe-stat: a file reached by another spelling of its path is not its own sibling" {
    ln -s "${HAYSTACK}" "${BATS_TEST_TMPDIR}/alias"
    run --separate-stderr stats "${BATS_TEST_TMPDIR}/alias/wip/app.py"
    assert_success

    local siblings
    siblings=$(printf '%s\n' "${output}" | fact_value colinked_path)
    assert_equal "${siblings}" "${HAYSTACK}/notes/modal/.assets/app.py"
}
