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
    # the probe resolves its root with pwd -P, and the bats temp directory is
    # reached through a symlink, so compare resolved paths or nothing matches
    HAYSTACK="$(cd "${BATS_TEST_TMPDIR}/haystack" && pwd -P)"
}

function names() {
    probe probe-names --root "${HAYSTACK}" --format jsonl "${@}"
}

function assert_matches_golden() {
    local -r name="${1}"
    shift

    local produced
    produced=$(probe probe-names --root "${HAYSTACK}" --format text "${@}" 2>/dev/null || true)
    produced=${produced//"${HAYSTACK}"/@HAYSTACK@}

    local -r golden="${FIXTURES}/golden/${name}.txt"
    [ -f "${golden}" ] || fail "no golden file: ${golden}"

    if ! diff <(printf '%s\n' "${produced}") "${golden}" >/dev/null; then
        diff <(printf '%s\n' "${produced}") "${golden}" >&3 || true
        fail "the text table no longer matches ${name}"
    fi
}

function hit_paths() {
    jq --raw-output 'select(.type == "hit") | .path'
}

@test "probe-names: the planted directory is the first hit and is a directory" {
    run --separate-stderr names --needle agent-introspection
    assert_success

    local first kind
    first=$(printf '%s\n' "${output}" | hit_paths | head --lines=1)
    kind=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .kind' | head --lines=1)

    assert_equal "${first}" "${HAYSTACK}/notes/agent-introspection"
    assert_equal "${kind}" "dir"
}

@test "probe-names: an entry named for two needles outranks one named for one" {
    run --separate-stderr names --min 2 --needle migration --needle rollback
    assert_success

    local paths
    paths=$(printf '%s\n' "${output}" | hit_paths)
    assert_equal "${paths}" "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"

    run --separate-stderr names --min 2 --needle migration --needle rollback
    local distinct of
    distinct=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .distinct' | head --lines=1)
    of=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .of' | head --lines=1)
    assert_equal "${distinct}" "2"
    assert_equal "${of}" "2"

    # the decoy repeats one needle many times and must still rank below
    run --separate-stderr names --needle migration --needle rollback
    local first
    first=$(printf '%s\n' "${output}" | hit_paths | head --lines=1)
    assert_equal "${first}" "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"
}

@test "probe-names: no copy inside a pruned directory is ever reported" {
    run --separate-stderr names --needle SKILL --needle agent-introspection
    assert_success

    local paths noise
    paths=$(printf '%s\n' "${output}" | hit_paths)
    for noise in node_modules .git .venv vendor .terraform "Library/Caches" "Code/User/History"; do
        if printf '%s\n' "${paths}" | grep --quiet --fixed-strings "/${noise}/"; then
            fail "a copy under ${noise} was reported"
        fi
    done
}

@test "probe-names: an absolute exclude and a relative one both drop the subtree" {
    run --separate-stderr names --needle migration --exclude "${HAYSTACK}/projects"
    assert_failure 1

    run --separate-stderr names --needle migration --exclude '*/alpha'
    assert_failure 1

    # without the exclude the same needle is found, so the exclude is what did it
    run --separate-stderr names --needle migration
    assert_success
}

@test "probe-names: a discovered .needleignore hides the entry and --no-ignore-file restores it" {
    run --separate-stderr names --needle ignored-note
    assert_failure 1

    run --separate-stderr names --no-ignore-file --needle ignored-note
    assert_success
    assert_output --partial "ignored-note.md"
}

@test "probe-names: a needle nobody is named for exits 1 with the haystack alone" {
    run --separate-stderr names --needle zzzznope
    assert_failure 1

    local types
    types=$(printf '%s\n' "${output}" | jq --raw-output --slurp '[.[].type] | unique | join(",")')
    assert_equal "${types}" "haystack"
    [[ "${stderr}" == *"no directory or file is named"* ]] || fail "stderr does not say so: ${stderr}"
}

@test "probe-names: the text table still matches the golden captures of the old script" {
    # find-needle.bash 1.3.0 was the oracle until 200m-wkis deleted it; these
    # captures are what is left of it, with the fixture root replaced by a
    # placeholder because the fixture lives in a fresh directory every run
    assert_matches_golden names-agent-introspection --no-ignore-file --needle agent-introspection
    assert_matches_golden names-min2 --min 2 --needle migration --needle rollback

    run bash -c "probe probe-names --root '${HAYSTACK}' --format text --needle agent-introspection 2>/dev/null | head -1"
    assert_output "RANK     KW  TYPE  PATH"
}

@test "probe-names: a path under HOME renders with a tilde in the text table" {
    local -r fake_home="${HAYSTACK}/projects"

    run bash -c "HOME='${fake_home}' probe probe-names --root '${HAYSTACK}' --format text --needle migration-rollback 2>/dev/null"
    assert_success
    # a literal tilde is what the table must print, so no expansion is wanted
    # shellcheck disable=SC2088
    assert_output --partial "~/alpha/.local/plans/migration-rollback.md"
}

@test "probe-names: --dir and --path are accepted, warned about, and change nothing" {
    local with without
    without=$(probe probe-names --root "${HAYSTACK}" --format text --needle migration 2>/dev/null)
    with=$(probe probe-names --root "${HAYSTACK}" --format text --dir notes --path "${HAYSTACK}/wip" --needle migration 2>/dev/null)
    assert_equal "${with}" "${without}"

    run --separate-stderr names --dir notes --needle migration
    [[ "${stderr}" == *"ignoring --dir and --path"* ]] || fail "no warning: ${stderr}"
}

@test "probe-names: the haystack record counts what was walked and lists the prunes" {
    run --separate-stderr names --needle agent-introspection
    assert_success

    local considered
    considered=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .entries_considered')
    [ "${considered}" -gt 0 ] || fail "entries_considered is ${considered}"

    run --separate-stderr names --needle agent-introspection
    local prunes
    prunes=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .prunes | join(" ")')
    assert_equal "${prunes}" "$(printf '%s ' "${PRUNE_DIRS[@]}" | sed 's/ $//')"
}

@test "probe-names: --help lists every flag and no flag that does not exist" {
    run --separate-stderr probe probe-names --help
    assert_success
    assert_output ""

    local flag
    for flag in --needle --root --exclude --no-default-excludes --ignore-file --no-ignore-file --min --top --surface --format --dir --path --help; do
        [[ "${stderr}" == *"${flag}"* ]] || fail "--help omits ${flag}"
    done

    # the reverse direction: a flag in the usage text that no case arm parses
    local parsed
    parsed=$(grep --extended-regexp '^ +(--[a-z-]+ \| )*--[a-z-]+\)$' \
        "${SKILL_ROOT}/scripts/probe-names.bash" | tr --delete ' )' | tr '|' '\n' | sort --unique)

    local mentioned named
    mentioned=$(printf '%s\n' "${stderr}" | grep --only-matching -- '--[a-z-]*' | sort --unique)
    while IFS= read -r named; do
        [ -n "${named}" ] || continue
        printf '%s\n' "${parsed}" | grep --quiet --line-regexp --fixed-strings -- "${named}" ||
            fail "--help names a flag the probe does not parse: ${named}"
    done <<<"${mentioned}"
}

@test "probe-names: a cut table says so, and the haystack record carries matched and shown" {
    run --separate-stderr names --needle migration --needle notes --top 1
    assert_success

    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .matched')" "3"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .shown')" "1"
    [[ "${stderr}" == *"reported 1 of 3 name match(es)"* ]] || fail "stderr does not say the table was cut: ${stderr}"
}

@test "probe-names: the distribution of matches by top-level directory is an orienteering record" {
    run --separate-stderr names --needle migration --needle notes --top 1
    assert_success

    local distribution
    distribution=$(printf '%s\n' "${output}" |
        jq --compact-output 'select(.type == "orienteering") | .by_top_level')
    assert_equal "${distribution}" '{"projects":2,"notes":1}'

    # the text table shows the cut and the distribution under it, so twenty
    # rows of one directory cannot hide the hundreds in another
    run bash -c "probe probe-names --root '${HAYSTACK}' --format text --needle migration --needle notes --top 1 2>/dev/null"
    assert_success
    assert_output --partial "1 of 3 shown"
    assert_output --partial "matches by top-level directory"
    assert_output --regexp "projects +2"
    assert_output --regexp "notes +1"
}

@test "probe-names: --exclude-nested-repos drops every entry inside a repository below the root" {
    mkdir -p "${HAYSTACK}/vendored/agent-introspection/.git" "${HAYSTACK}/vendored/agent-introspection/docs"
    touch "${HAYSTACK}/vendored/agent-introspection/docs/agent-introspection.md"

    run --separate-stderr names --needle agent-introspection
    assert_success
    assert_output --partial "vendored/agent-introspection/docs"

    run --separate-stderr names --needle agent-introspection --exclude-nested-repos
    assert_success
    refute_output --partial "vendored/agent-introspection"
    assert_output --partial "${HAYSTACK}/notes/agent-introspection"
    # the planted one plus the fixture's own repo directory; the root's .git is not counted
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .nested_repos_excluded')" "2"
}
