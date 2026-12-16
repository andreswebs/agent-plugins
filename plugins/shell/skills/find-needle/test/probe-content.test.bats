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

function content() {
    probe probe-content --root "${HAYSTACK}" --format jsonl "${@}"
}

function hit_paths() {
    jq --raw-output 'select(.type == "hit") | .path'
}

# The golden files were captured from find-needle.bash 1.3.0 before it was
# deleted, with the fixture root replaced by a placeholder because the fixture
# lives in a fresh temporary directory on every run.
function assert_matches_golden() {
    local -r name="${1}"
    shift

    local produced
    produced=$(probe probe-content --root "${HAYSTACK}" --format text "${@}" 2>/dev/null || true)
    produced=${produced//"${HAYSTACK}"/@HAYSTACK@}

    local -r golden="${FIXTURES}/golden/${name}.txt"
    [ -f "${golden}" ] || fail "no golden file: ${golden}"

    if ! diff <(printf '%s\n' "${produced}") "${golden}" >/dev/null; then
        diff <(printf '%s\n' "${produced}") "${golden}" >&3 || true
        fail "the text table no longer matches ${name}"
    fi
}

@test "probe-content: the file matching both needles is the top hit with distinct 2" {
    run --separate-stderr content --needle migration --needle rollback
    assert_success

    local first distinct
    first=$(printf '%s\n' "${output}" | hit_paths | head --lines=1)
    distinct=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .distinct' | head --lines=1)

    assert_equal "${first}" "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"
    assert_equal "${distinct}" "2"
}

@test "probe-content: one keyword repeated cannot outrank two keywords once each" {
    run --separate-stderr content --all --needle migration --needle rollback
    assert_success

    local paths
    paths=$(printf '%s\n' "${output}" | hit_paths)
    assert_equal "$(printf '%s\n' "${paths}" | head --lines=1)" \
        "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"

    run --separate-stderr content --all --needle migration --needle rollback
    local decoy_score decoy_occurrences
    decoy_score=$(printf '%s\n' "${output}" |
        jq --raw-output 'select(.type == "hit") | select(.path | endswith("repeated-keyword.md")) | .score')
    decoy_occurrences=$(printf '%s\n' "${output}" |
        jq --raw-output 'select(.type == "hit") | select(.path | endswith("repeated-keyword.md")) | .occurrences')

    assert_equal "${decoy_occurrences}" "25"
    [ "${decoy_score}" -lt 200 ] || fail "the decoy scored ${decoy_score}, above a two-keyword file"
}

@test "probe-content: --min drops every file matching fewer needles" {
    # the default --dir .local, so the haystack's own .needleignore applies and
    # the refs/ copy stays out; --all would widen past that ignore file
    run --separate-stderr content --min 3 --needle migration --needle rollback --needle cutover
    assert_success
    local paths
    paths=$(printf '%s\n' "${output}" | hit_paths)
    assert_equal "${paths}" "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"

    run --separate-stderr content --min 3 --needle migration --needle rollback --needle zzzznope
    assert_failure 1
}

@test "probe-content: a needle present only in the filename counts as distinct" {
    # 'plans' is only in the path, 'cutover' only in the body: two distinct
    # needles, one path hit
    run --separate-stderr content --min 2 --needle plans --needle cutover
    assert_success

    local hit
    hit=$(printf '%s\n' "${output}" | jq --compact-output 'select(.type == "hit")' | head --lines=1)

    run jq --raw-output '[.distinct, .path_hits] | map(tostring) | join("|")' <<<"${hit}"
    assert_output "2|1"

    run jq --raw-output '.path' <<<"${hit}"
    assert_output "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"
}

@test "probe-content: --dir, --all and --path bound the haystack differently" {
    run --separate-stderr content --needle chaosphere
    assert_failure 1

    run --separate-stderr content --all --needle chaosphere
    assert_success
    assert_output --partial "notes/agent-introspection/SKILL.md"

    run --separate-stderr content --path "${HAYSTACK}/notes/agent-introspection" --needle chaosphere
    assert_success
    assert_output --partial "notes/agent-introspection/SKILL.md"

    # --path suppresses the default --dir, so the .local plan is out of scope
    run --separate-stderr content --path "${HAYSTACK}/notes/agent-introspection" --needle migration
    assert_failure 1
}

@test "probe-content: the haystack .needleignore and both exclude forms all filter" {
    run --separate-stderr content --needle cutover
    assert_success
    refute_output --partial "refs/ignored-note.md"

    run --separate-stderr content --no-ignore-file --needle cutover
    assert_success
    assert_output --partial "refs/ignored-note.md"

    # a relative exclude is handed to fd, which runs inside each haystack, so
    # a bare name matches at any depth below it
    run --separate-stderr content --exclude plans --needle rollback
    assert_failure 1

    # an absolute exclude can never match fd's relative walk, so it prunes
    # whole haystack directories instead
    run --separate-stderr content --exclude "${HAYSTACK}/projects" --needle rollback
    assert_failure 1
}

@test "probe-content: --ext widens the pass to another extension" {
    run --separate-stderr content --needle cutover
    assert_success
    refute_output --partial "migration-notes.txt"

    run --separate-stderr content --ext txt --needle cutover
    assert_success
    assert_output --partial "migration-notes.txt"
}

@test "probe-content: the time bounds exclude by age, and a typo is a usage error" {
    run --separate-stderr content --all --newer 30days --needle cutover
    assert_success
    refute_output --partial "migration-rollback.md"

    run --separate-stderr content --all --older 300days --needle cutover
    assert_success
    assert_output --partial "migration-rollback.md"
    refute_output --partial "migration-notes.txt"

    run --separate-stderr content --newer sixmonths --needle cutover
    assert_failure 64
    [[ "${stderr}" == *"not a valid date or duration"* ]] || fail "no typo message: ${stderr}"
}

@test "probe-content: inside a hunt the haystack must be declared, not defaulted" {
    run --separate-stderr env "FIND_NEEDLE_HUNT=abc" \
        "${SKILL_ROOT}/scripts/probe-content.bash" --root "${HAYSTACK}" --needle migration
    assert_failure 64
    [[ "${stderr}" == *"hunt declare"* ]] || fail "stderr does not name hunt declare: ${stderr}"
    [[ "${stderr}" == *"--ext"* ]] || fail "stderr does not name the missing --ext: ${stderr}"

    run --separate-stderr env "FIND_NEEDLE_HUNT=abc" \
        "${SKILL_ROOT}/scripts/probe-content.bash" --root "${HAYSTACK}" --ext md --all --needle migration
    assert_success
}

@test "probe-content: the text table still matches the golden captures of the old script" {
    assert_matches_golden content-defaults --needle migration --needle rollback
    assert_matches_golden content-min2-lines1 --min 2 --lines 1 \
        --needle migration --needle rollback --needle cutover
    assert_matches_golden content-all-md-txt --all --ext md --ext txt \
        --needle migration --needle cutover
}

@test "probe-content: --near boosts a matching file and never admits a non-matching one" {
    local -r hinted="${HAYSTACK}/projects/alpha/.local/hinted"
    mkdir -p "${hinted}"
    printf 'nothing relevant at all\n' >"${hinted}/bystander.md"

    # the bystander sits under the hint and matches no needle, so the hint must
    # not be able to pull it into the table: a prior reorders evidence, it does
    # not manufacture it
    run --separate-stderr probe probe-content --root "${HAYSTACK}" --all --ext md \
        --top 0 --lines 0 --near "${hinted}" --needle migration
    assert_success
    refute_output --partial "bystander.md"
}

@test "probe-content: find-needle.bash is a front end and keeps no search logic of its own" {
    local -r front="${SKILL_ROOT}/scripts/find-needle.bash"
    [ -x "${front}" ] || fail "step zero's command is not installed at ${front}"

    # The scoring has one home. A second copy here is how step zero and step 3
    # would start giving different answers about the same files, which is why
    # the old standalone script was not restored as it was written.
    local constant
    for constant in SCORE_PER_KEYWORD SCORE_PER_PATH_HIT SCORE_PER_NEAR_HIT OCCURRENCES_CAP; do
        if grep --quiet --extended-regexp "^ *(readonly )?${constant}=" "${front}"; then
            fail "find-needle.bash defines ${constant}; the probe owns the scoring"
        fi
    done

    # It ranks nothing itself: the probes do, and it renders what they return.
    local probe
    for probe in probe-content probe-names; do
        grep --quiet --fixed-strings "${probe}" "${front}" ||
            fail "find-needle.bash does not delegate to ${probe}"
    done
}

@test "probe-content: files tied on score share a rank, and the tie is broken by evidence not alphabet" {
    local -r tied="${HAYSTACK}/projects/alpha/.local/plans/tied"
    mkdir -p "${tied}/deeper"
    # a.md sorts first alphabetically but has fewer occurrences than z.md, and
    # both saturate the per-needle cap, so their scores are equal
    yes "zebra" | head --lines=30 >"${tied}/a.md"
    yes "zebra" | head --lines=40 >"${tied}/z.md"
    yes "zebra" | head --lines=40 >"${tied}/deeper/m.md"
    echo "zebra once" >"${tied}/once.md"

    run --separate-stderr content --needle zebra --top 0
    assert_success

    local ranks paths
    ranks=$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .rank' | paste --serial --delimiters=,)
    paths=$(printf '%s\n' "${output}" | hit_paths | sed "s#${tied}/##" | paste --serial --delimiters=,)
    assert_equal "${ranks}" "1,1,1,4"
    assert_equal "${paths}" "z.md,deeper/m.md,a.md,once.md"

    run --separate-stderr content --needle zebra --top 0
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "hit") | .tied' | paste --serial --delimiters=,)" "true,true,true,false"
    [[ "${stderr}" == *"3 file(s) tied at the top score"* ]] || fail "stderr does not announce the tie: ${stderr}"
}

@test "probe-content: the haystack record and the summary say how many matched and how many were shown" {
    local -r many="${HAYSTACK}/projects/alpha/.local/plans/many"
    mkdir -p "${many}"
    local i
    for ((i = 0; i < 5; i++)); do
        echo "quokka" >"${many}/${i}.md"
    done

    run --separate-stderr content --needle quokka --top 2
    assert_success
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .matched')" "5"
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .shown')" "2"
    [[ "${stderr}" == *"reported 2 of 5 matching file(s)"* ]] || fail "stderr does not say the table was cut: ${stderr}"
}

@test "probe-content: --help states the scoring constants and the occurrence cap" {
    run --separate-stderr probe probe-content --help
    assert_success
    [[ "${stderr}" == *"100 per distinct needle"* ]] || fail "no keyword weight in help: ${stderr}"
    [[ "${stderr}" == *"25 per needle"* ]] || fail "no path weight or cap in help: ${stderr}"
    [[ "${stderr}" == *"capped at 25"* ]] || fail "no cap in help: ${stderr}"
}

@test "probe-content: --exclude-nested-repos drops files inside a repository below the root" {
    mkdir -p "${HAYSTACK}/projects/alpha/.local/plans/vendored/.git"
    printf '# Vendored\n\nmigration rollback notes copied from upstream\n' \
        >"${HAYSTACK}/projects/alpha/.local/plans/vendored/README.md"

    run --separate-stderr content --needle migration --needle rollback
    assert_success
    assert_output --partial "vendored/README.md"

    run --separate-stderr content --needle migration --needle rollback --exclude-nested-repos
    assert_success
    refute_output --partial "vendored/README.md"
    assert_output --partial "migration-rollback.md"
    # the planted one plus the fixture's own repo directory
    assert_equal "$(printf '%s\n' "${output}" | jq --raw-output 'select(.type == "haystack") | .nested_repos_excluded')" "2"

    # the root is a repository itself in the fixture, and is not excluded
    run --separate-stderr content --needle migration --needle rollback --exclude-nested-repos --all
    assert_success
    assert_output --partial "migration-rollback.md"
}
