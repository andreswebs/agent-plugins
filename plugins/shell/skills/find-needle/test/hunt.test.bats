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
    FIND_NEEDLE_STATE_HOME="${BATS_TEST_TMPDIR}/state"
    export FIND_NEEDLE_STATE_HOME
    # a few assertions pipe hunt through `bash -c`, which is a fresh shell
    export -f hunt
}

teardown() {
    rm -f "${SKILL_ROOT}/scripts/probe-fixture.bash"
}

# shellcheck disable=SC2329
function hunt() {
    "${FIND_NEEDLE_TEST_DIR}/../scripts/hunt.bash" "${@}"
}

function hunt_dir() {
    echo "${FIND_NEEDLE_STATE_HOME}/find-needle/hunts/${1}"
}

function new_location_hunt() {
    hunt new --type location --question "where is the agent introspection note" \
        --needle agent-introspection
}

# A content pass with every axis at its widest, which is the only thing that
# clears the filesystem surface. A names pass no longer does, however wide it
# walked, because it reads no file at all.
function sweep_filesystem() {
    local -r id="${1}"
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --all >/dev/null 2>&1
    hunt run content --hunt "${id}" --any-ext --needle no-such-thing-anywhere \
        >/dev/null 2>&1 || true
}

# verdict.jq asks whether the swept root reaches the home directory, so for the
# duration of the verdict the fixture haystack has to be that home.
function verdict_at_home() {
    HOME="${HAYSTACK}" hunt verdict "${@}"
}

@test "hunt new: prints an id and writes a hunt.json that says what was asked" {
    local id
    id=$(new_location_hunt)
    [ -n "${id}" ] || fail "no id on stdout"

    local -r file="$(hunt_dir "${id}")/hunt.json"
    [ -f "${file}" ] || fail "no hunt.json at ${file}"

    run jq --raw-output '[.type, .question, .needles[0], .status, (.verdict | tostring)] | join("|")' "${file}"
    assert_success
    assert_output "location|where is the agent introspection note|agent-introspection|open|null"
}

@test "hunt run: refuses before the gate and names the gate" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt run names --hunt "${id}" --needle agent-introspection
    assert_failure 64
    [[ "${stderr}" == *"hunt gate"* ]] || fail "stderr does not name the gate: ${stderr}"
    [ ! -e "$(hunt_dir "${id}")/runs/001-names.jsonl" ] || fail "a run was recorded before the gate"
}

@test "hunt gate: --location-default reaches the filesystem and nothing else" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt gate --hunt "${id}" --location-default
    assert_success

    local -r file="$(hunt_dir "${id}")/surfaces.json"
    run jq --raw-output '[.[] | select(.reachable) | .name] | join(",")' "${file}"
    assert_output "filesystem"

    run jq --raw-output '[.[] | select(.reachable | not) | .name] | join(",")' "${file}"
    assert_output "shell-history,editor-history,transcript,git,backup"

    run jq --raw-output '[.[] | select(.reachable | not) | .reason] | unique | join(",")' "${file}"
    assert_output "location hunt"

    run jq --raw-output '[.[] | select(.reachable | not) | .disposition] | unique | join(",")' "${file}"
    assert_output "unreachable"
}

@test "hunt gate: refuses a name outside the vocabulary, a reachable service, and a probeless surface" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt gate --hunt "${id}" --surface bogus:reachable
    assert_failure 64
    [[ "${stderr}" == *"is not a surface"* ]] || fail "no vocabulary message: ${stderr}"
    [[ "${stderr}" == *"filesystem"* ]] || fail "the vocabulary is not listed: ${stderr}"

    run --separate-stderr hunt gate --hunt "${id}" --surface "service:modal:reachable"
    assert_failure 64
    [[ "${stderr}" == *"only be declared unreachable"* ]] || fail "a reachable service was allowed: ${stderr}"

    run --separate-stderr hunt gate --hunt "${id}" --surface "editor-history:reachable"
    assert_failure 64
    [[ "${stderr}" == *"no probe in this version"* ]] || fail "a probeless surface was allowed: ${stderr}"

    run --separate-stderr hunt gate --hunt "${id}" --surface "editor-history:reachable:manual" \
        --surface "service:modal:unreachable:remote control plane, not queried by design"
    assert_success

    run jq --raw-output 'first(.[] | select(.name == "editor-history")) | .plan' "$(hunt_dir "${id}")/surfaces.json"
    assert_output "manual"
}

@test "hunt gate: refuses an unreachable surface with no reason, and an empty list" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt gate --hunt "${id}" --surface "git:unreachable"
    assert_failure 64
    [[ "${stderr}" == *"no reason given"* ]] || fail "a reasonless refusal was allowed: ${stderr}"

    run --separate-stderr hunt gate --hunt "${id}"
    assert_failure 64
    [[ "${stderr}" == *"empty"* ]] || fail "an empty list was allowed: ${stderr}"
}

@test "hunt gate: a second gate on the same hunt is refused, because the list is frozen" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt gate --hunt "${id}" --location-default
    assert_success

    run --separate-stderr hunt gate --hunt "${id}" --surface "filesystem:reachable"
    assert_failure 64
    [[ "${stderr}" == *"already frozen"* ]] || fail "the list was not frozen: ${stderr}"
    [[ "${stderr}" == *"after searching"* ]] || fail "the refusal does not say why: ${stderr}"
}

@test "hunt run: records the probe's output, its metadata, and marks the surface searched" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle agent-introspection
    assert_success

    local -r directory=$(hunt_dir "${id}")
    [ -f "${directory}/runs/001-names.jsonl" ] || fail "no records recorded"
    [ -f "${directory}/runs/001-names.meta.json" ] || fail "no metadata recorded"

    run jq --raw-output --slurp '[.[] | select(.type == "hit") | .path] | length' "${directory}/runs/001-names.jsonl"
    assert_output "1"

    run jq --raw-output '[(.run), (.probe), (.exit | tostring), (.surface)] | join("|")' "${directory}/runs/001-names.meta.json"
    assert_output "001|names|0|filesystem"

    run jq --raw-output 'first(.[] | select(.name == "filesystem")) | .disposition' "${directory}/surfaces.json"
    assert_output "searched"

    # the recorded argv must name the probe by path under scripts/, never by PATH
    run jq --raw-output '.argv[0]' "${directory}/runs/001-names.meta.json"
    assert_output "${SKILL_ROOT}/scripts/probe-names.bash"
}

@test "hunt run: exit 1 is searched, exit 2 is unreachable with its reason, a crash stays pending" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    local -r directory=$(hunt_dir "${id}")

    run --separate-stderr hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle zzzznope
    assert_success
    run jq --raw-output 'first(.[] | select(.name == "filesystem")) | .disposition' "${directory}/surfaces.json"
    assert_output "searched"

    # a probe whose contract exits are driven from the outside, so 2 and 70 can
    # be exercised without breaking a real probe
    local second
    second=$(new_location_hunt)
    hunt gate --hunt "${second}" --location-default >/dev/null 2>&1
    # teardown removes it: a RETURN trap here would fire on the next helper
    # function that returns and delete the probe mid-test
    cp "${FIXTURES}/probe-exit.bash" "${SKILL_ROOT}/scripts/probe-fixture.bash"

    run --separate-stderr hunt run fixture --hunt "${second}" --surface filesystem --exit 2
    assert_success
    run jq --raw-output 'first(.[] | select(.name == "filesystem")) | [.disposition, .reason] | join("|")' \
        "$(hunt_dir "${second}")/surfaces.json"
    assert_output "unreachable|the fixture surface is declared unreachable"

    local third
    third=$(new_location_hunt)
    hunt gate --hunt "${third}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt run fixture --hunt "${third}" --surface filesystem --exit 70
    assert_failure 70
    run jq --raw-output 'first(.[] | select(.name == "filesystem")) | .disposition' "$(hunt_dir "${third}")/surfaces.json"
    assert_output "pending"
    [ -f "$(hunt_dir "${third}")/runs/001-fixture.meta.json" ] || fail "the failed run was not recorded"
}

@test "hunt declare: the content probe refuses until a haystack is claimed" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt run content --hunt "${id}" --needle migration
    assert_failure 64
    [[ "${stderr}" == *"hunt declare"* ]] || fail "stderr does not name hunt declare: ${stderr}"

    run --separate-stderr hunt declare --hunt "${id}" --root "${HAYSTACK}" --ext md --all
    assert_success

    run jq --raw-output '.declared | [.root, (.extensions | join(",")), (.all | tostring)] | join("|")' \
        "$(hunt_dir "${id}")/hunt.json"
    assert_output "${HAYSTACK}|md|true"

    # with the claim recorded the pass proceeds, and the declaration is what
    # supplies the haystack the probe refuses to default inside a hunt
    run --separate-stderr hunt run content --hunt "${id}" --needle migration
    assert_success
    [[ "${stderr}" != *"hunt declare"* ]] || fail "still asking for a declaration: ${stderr}"

    run --separate-stderr hunt declare --hunt "${id}" --root "${HAYSTACK}/nowhere"
    assert_failure 64
    [[ "${stderr}" == *"itself a finding"* ]] || fail "a missing root was accepted: ${stderr}"
}

@test "hunt new: two hunts in the same second get distinct ids" {
    local first second
    first=$(new_location_hunt)
    second=$(new_location_hunt)

    [ "${first}" != "${second}" ] || fail "both hunts got the id ${first}"
    [ -f "$(hunt_dir "${first}")/hunt.json" ] || fail "the first hunt lost its file"
    [ -f "$(hunt_dir "${second}")/hunt.json" ] || fail "the second hunt lost its file"
}

@test "hunt run: the table it prints is the probe's own text table" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    local through_hunt direct
    through_hunt=$(hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle agent-introspection 2>/dev/null)
    direct=$(probe probe-names --root "${HAYSTACK}" --format text --needle agent-introspection 2>/dev/null)

    assert_equal "${through_hunt}" "${direct}"
}

@test "hunt --help names every subcommand, and every one it names is dispatched" {
    run --separate-stderr hunt --help
    assert_success

    local subcommand
    for subcommand in "hunt new" "hunt gate" "hunt declare" "hunt run" "hunt confirm" \
        "hunt verdict" "hunt report" "hunt list" "hunt show" "hunt note" \
        "hunt dream" "hunt hypothesis"; do
        [[ "${stderr}" == *"${subcommand}"* ]] || fail "--help omits ${subcommand}"
    done
    # every subcommand is available now, so nothing is marked otherwise
    refute_output --partial "Not yet available"
    [[ "${stderr}" != *"Not yet available"* ]] || fail "--help still marks something unavailable"

    local -r help="${stderr}"
    local parsed named
    parsed=$(grep --extended-regexp '^ +[a-z|-]+\)$' "${SKILL_ROOT}/scripts/hunt.bash" |
        tr --delete ' )' | tr '|' '\n' | sort --unique)

    # the reverse direction: a subcommand in the help text that main does not dispatch
    while IFS= read -r named; do
        [ -n "${named}" ] || continue
        printf '%s\n' "${parsed}" | grep --quiet --line-regexp --fixed-strings -- "${named}" ||
            fail "--help names a subcommand hunt does not dispatch: ${named}"
    done < <(printf '%s\n' "${help}" | grep --only-matching '^  hunt [a-z]*' |
        awk '{print $2}' | sort --unique)
}

@test "hunt confirm: the stat facts land in the audit trail and the path lands in hunt.json" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --all >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" \
        --correction "it was under wip, not under notes"
    assert_success

    local -r directory=$(hunt_dir "${id}")
    [ -f "${directory}/runs/002-stat.jsonl" ] || fail "the stat run is not in the audit trail"

    run jq --raw-output --slurp \
        '[.[] | select(.type == "fact") | select(.key == "nlink") | .value] | join(",")' \
        "${directory}/runs/002-stat.jsonl"
    assert_output "2"

    run jq --raw-output --slurp \
        '[.[] | select(.key == "colinked_path")] | length' "${directory}/runs/002-stat.jsonl"
    assert_output "1"

    run jq --raw-output '.confirmed | [.path, .run, (.corrections | length | tostring)] | join("|")' \
        "${directory}/hunt.json"
    assert_output "${HAYSTACK}/wip/app.py|002|1"
}

@test "hunt confirm: without a correction it asks for one, and two corrections land verbatim" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py"
    assert_success
    [[ "${stderr}" == *"what was wrong about the original description"* ]] ||
        fail "no correction prompt: ${stderr}"

    local second
    second=$(new_location_hunt)
    hunt gate --hunt "${second}" --location-default >/dev/null 2>&1

    local -r awkward='the "wip" copy was the original \ not the notes one'
    run --separate-stderr hunt confirm --hunt "${second}" "${HAYSTACK}/wip/app.py" \
        --correction "${awkward}" --correction "there were two paths, not one"
    assert_success

    run jq --raw-output '.confirmed.corrections[0]' "$(hunt_dir "${second}")/hunt.json"
    assert_output "${awkward}"
    run jq --raw-output '.confirmed.corrections[1]' "$(hunt_dir "${second}")/hunt.json"
    assert_output "there were two paths, not one"
}

@test "hunt confirm: a path that does not exist confirms nothing" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt confirm --hunt "${id}" "${HAYSTACK}/nowhere/at/all.py"
    assert_failure 1
    # keep it: the next `run` overwrites $stderr
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"itself a finding"* ]] || fail "the refusal says nothing useful: ${refusal}"

    run jq --raw-output '.confirmed | tostring' "$(hunt_dir "${id}")/hunt.json"
    assert_output "null"
}

@test "hunt verdict: a confirmed path is FOUND, and the verdict is recorded" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" --correction "under wip" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "FOUND"
    assert_output --partial "the needle is at ${HAYSTACK}/wip/app.py"

    local -r directory=$(hunt_dir "${id}")
    run jq --raw-output '[.verdict, .path, .facts_run, .id] | join("|")' "${directory}/verdict.json"
    assert_output "FOUND|${HAYSTACK}/wip/app.py|002|${id}"

    run jq --raw-output '[.verdict, .status] | join("|")' "${directory}/hunt.json"
    assert_output "FOUND|closed"
}

@test "hunt verdict: a pending surface refuses the verdict and names the run that clears it" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_failure 1
    assert_output ""
    [[ "${stderr}" == *"filesystem"* ]] || fail "the pending surface is not named: ${stderr}"
    [[ "${stderr}" == *"hunt run content --all --any-ext"* ]] ||
        fail "the clearing command is not the wide content run: ${stderr}"
    [ ! -e "$(hunt_dir "${id}")/verdict.json" ] || fail "a refused verdict was written anyway"
}

@test "hunt verdict: a searched surface with nothing on it is NOT PROVEN with its bounds" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    sweep_filesystem "${id}"

    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_success
    assert_line --index 0 "NOT PROVEN"
    assert_output --partial "the search was bounded to the surfaces listed"
    assert_output --partial "filesystem: searched"
    assert_output --partial "git: unreachable (location hunt)"

    # the whole frozen list is printed, so a reader sees what was not searched
    local surface
    for surface in filesystem shell-history editor-history transcript git backup; do
        assert_output --partial "${surface}:"
    done
}

@test "hunt verdict: no line of a NOT PROVEN verdict reads as an absence" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    sweep_filesystem "${id}"

    run verdict_at_home --hunt "${id}"
    assert_success

    local forbidden
    for forbidden in "never" "did not" "no evidence" "does not exist" "was not found"; do
        if printf '%s\n' "${output}" | grep --quiet --ignore-case --fixed-strings "${forbidden}"; then
            fail "the verdict reads as an absence: ${forbidden}"
        fi
    done
}

@test "hunt verdict: a narrow content pass leaves the filesystem pending, however cleanly it ran" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --dir .local --ext md >/dev/null 2>&1
    hunt run content --hunt "${id}" --needle no-such-thing-anywhere >/dev/null 2>&1 || true

    # the surface is still marked searched, because a pass did run over it
    run jq --raw-output 'first(.[] | select(.name == "filesystem")) | .disposition' \
        "$(hunt_dir "${id}")/surfaces.json"
    assert_output "searched"

    # but a sample is not a sweep, so the verdict refuses anyway
    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_failure 1
    [[ "${stderr}" == *"filesystem"* ]] || fail "the sampled surface is not named: ${stderr}"
    [[ "${stderr}" == *"--all --any-ext"* ]] ||
        fail "the refusal does not name a sweeping run: ${stderr}"
}

@test "hunt verdict: a names pass never sweeps the filesystem, however wide it walked" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    # probe-names always walks the whole root with no type filter, so it looks
    # maximally wide on every axis the rule checks, and still reads no file
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle zzzznope >/dev/null 2>&1 || true

    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_failure 1
    [[ "${stderr}" == *"filesystem"* ]] || fail "a names pass cleared the surface: ${stderr}"
}

@test "hunt verdict: a sweep rooted short of home does not clear the surface" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    # every other axis is at its widest and the root still covers a subtree,
    # which is what makes the root an axis rather than the searcher's frame
    hunt declare --hunt "${id}" --root "${HAYSTACK}/projects" --all >/dev/null 2>&1
    hunt run content --hunt "${id}" --any-ext --needle no-such-thing-anywhere >/dev/null 2>&1 || true

    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_failure 1
    [[ "${stderr}" == *"filesystem"* ]] || fail "a subtree sweep cleared the surface: ${stderr}"
}

@test "hunt verdict: a sweep from home clears the surface and names the root it swept" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    sweep_filesystem "${id}"

    run verdict_at_home --hunt "${id}"
    assert_success
    assert_line --index 0 "NOT PROVEN"
    assert_output --partial "swept from ${HAYSTACK}"
}

@test "hunt report: refuses without a verdict, then writes report.md and prints its path" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt report --hunt "${id}"
    assert_failure 1
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"hunt verdict"* ]] || fail "the refusal does not name hunt verdict: ${refusal}"
    [ ! -e "$(hunt_dir "${id}")/report.md" ] || fail "a report was written without a verdict"

    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" --correction "under wip" >/dev/null 2>&1
    hunt verdict --hunt "${id}" >/dev/null 2>&1

    run --separate-stderr hunt report --hunt "${id}"
    assert_success
    assert_line --index 0 "Verdict: FOUND"
    assert_line --index 1 "$(hunt_dir "${id}")/report.md"
    [ -f "$(hunt_dir "${id}")/report.md" ] || fail "no report.md"
}

@test "hunt report: the report carries the run that holds the stat facts" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" --correction "under wip" >/dev/null 2>&1
    hunt verdict --hunt "${id}" >/dev/null 2>&1
    hunt report --hunt "${id}" >/dev/null 2>&1

    local -r report="$(hunt_dir "${id}")/report.md"

    run grep --count '^| .* | nlink | 2 |' "${report}"
    assert_output "1"

    # once as a register 1 fact row, and once in register 2's own inference
    # citing the facts it rests on
    run grep --count '^| .* | colinked_path | ' "${report}"
    assert_output "1"

    run grep --count 'from the inode and colinked_path facts of run 002' "${report}"
    assert_output "1"

    run grep --count '^| 002 | stat | filesystem | 0 |' "${report}"
    assert_output "1"

    run grep --count '^- under wip$' "${report}"
    assert_output "1"
}

@test "hunt report: report.md lints clean and has no line that is exactly three dashes" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    sweep_filesystem "${id}"
    verdict_at_home --hunt "${id}" >/dev/null 2>&1
    hunt report --hunt "${id}" >/dev/null 2>&1

    local -r report="$(hunt_dir "${id}")/report.md"

    run grep --count --line-regexp -- '---' "${report}"
    assert_failure
    assert_output "0"

    if ! command -v markdownlint-cli2 >/dev/null 2>&1; then
        skip "markdownlint-cli2 is not installed"
    fi

    local config=""
    if [ -f "${HOME}/.markdownlint.yaml" ]; then
        config="--config ${HOME}/.markdownlint.yaml"
    fi

    # shellcheck disable=SC2086
    run markdownlint-cli2 ${config} "${report}"
    assert_success
    assert_output --partial "0 issues"
}

@test "hunt list: one line per hunt, in id order, with the verdict or open" {
    local first second
    first=$(new_location_hunt)
    hunt gate --hunt "${first}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${first}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt confirm --hunt "${first}" "${HAYSTACK}/wip/app.py" --correction c >/dev/null 2>&1
    hunt verdict --hunt "${first}" >/dev/null 2>&1

    second=$(new_location_hunt)

    run --separate-stderr hunt list
    assert_success

    run bash -c "hunt list 2>/dev/null | wc -l | tr -d ' '"
    assert_output "2"

    run bash -c "hunt list 2>/dev/null | head --lines=1 | cut --fields=1,4"
    assert_output "$(printf '%s\tFOUND' "${first}")"

    run bash -c "hunt list 2>/dev/null | tail --lines=1 | cut --fields=1,4"
    assert_output "$(printf '%s\topen' "${second}")"
}

@test "hunt show: prints the frozen list and the audit trail, and composes no report" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt show --hunt "${id}"
    assert_success
    assert_output --partial "hunt: ${id}"
    assert_output --partial "question: where is the agent introspection note"
    assert_output --partial "verdict: none yet"
    assert_output --partial "  filesystem: searched"
    assert_output --partial "  git: unreachable (location hunt)"
    assert_output --partial "  001 names on filesystem exit 0"

    [ ! -e "$(hunt_dir "${id}")/report.md" ] || fail "hunt show composed a report"
}

@test "hunt show: a hunt before its gate says so rather than failing" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt show --hunt "${id}"
    assert_success
    assert_output --partial "not frozen yet"
    assert_output --partial "none recorded"
}

@test "hunt run: the content probe receives the declared haystack, and argv records it" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --dir .local --ext md >/dev/null 2>&1

    run --separate-stderr hunt run content --hunt "${id}" --needle migration --needle rollback
    assert_success

    local -r directory=$(hunt_dir "${id}")

    run jq --raw-output '.argv | join(" ")' "${directory}/runs/001-content.meta.json"
    assert_output --partial "--root ${HAYSTACK} --dir .local --ext md"

    run jq --raw-output --slurp \
        '[.[] | select(.type == "hit") | .path] | join(",")' "${directory}/runs/001-content.jsonl"
    assert_output "${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"
}

@test "hunt run: a declaration with --all and a path carrying a space survives the handoff" {
    local -r spaced="${HAYSTACK}/notes/a directory with spaces"
    mkdir -p "${spaced}"
    printf '# Spaced\n\nmigration notes\n' >"${spaced}/note.md"

    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --path "${spaced}" --ext md --all >/dev/null 2>&1

    run --separate-stderr hunt run content --hunt "${id}" --needle migration
    assert_success

    run jq --raw-output '.argv | join("|")' "$(hunt_dir "${id}")/runs/001-content.meta.json"
    assert_output --partial "--path|${spaced}|--ext|md|--all"
}

@test "hunt note: a decision lands in the journal verbatim" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt note --hunt "${id}" --kind decision 'widened to --all'
    assert_success

    local -r journal="$(hunt_dir "${id}")/journal.jsonl"
    [ -f "${journal}" ] || fail "no journal.jsonl"

    run bash -c "grep --count '' '${journal}'"
    assert_output "1"

    run jq --raw-output '[.kind, .text, (.run | tostring)] | join("|")' "${journal}"
    assert_output "decision|widened to --all|null"
}

@test "hunt note: text on stdin with quotes, backticks and a dollar sign lands byte-exact" {
    local id
    id=$(new_location_hunt)
    # single quotes on purpose: the dollar sign must reach the journal
    # shellcheck disable=SC2016
    local -r awkward='he said "no" and `ran` $HOME/wip -- twice \ over'

    printf '%s' "${awkward}" | hunt note --hunt "${id}" --kind observation >/dev/null 2>&1

    run jq --raw-output '.text' "$(hunt_dir "${id}")/journal.jsonl"
    assert_output "${awkward}"
}

@test "hunt note: --run must name a run that exists" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt note --hunt "${id}" --kind observation --run 1 'the top hit was a directory'
    assert_success

    run jq --raw-output '.run' "$(hunt_dir "${id}")/journal.jsonl"
    assert_output "001"

    run --separate-stderr hunt note --hunt "${id}" --kind observation --run 9 'about a run that never happened'
    assert_failure 64
    [[ "${stderr}" == *"no run 009"* ]] || fail "the refusal does not name the run: ${stderr}"
}

@test "hunt note: an unknown kind is refused with the six kinds named" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt note --hunt "${id}" --kind bogus 'text'
    assert_failure 64

    local kind
    for kind in fork decision dropped observation manual-search filter; do
        [[ "${stderr}" == *"${kind}"* ]] || fail "the refusal omits ${kind}: ${stderr}"
    done
}

@test "hunt note: a filter records a narrowing of a recorded run, on a probed surface, and needs the run" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt note --hunt "${id}" --kind filter --surface filesystem 'dropped the vendored rows'
    assert_failure 64
    [[ "${stderr}" == *"--run"* ]] || fail "a filter without a run is not refused for the right reason: ${stderr}"

    run --separate-stderr hunt note --hunt "${id}" --kind filter --run 1 --surface filesystem \
        'dropped every row inside a nested repository: 649 to 135'
    assert_success
    run jq --raw-output '[.kind, .run, .surface, .text] | join("|")' "$(hunt_dir "${id}")/journal.jsonl"
    assert_output "filter|001|filesystem|dropped every row inside a nested repository: 649 to 135"

    # a filter changes no disposition
    run jq --raw-output '.[] | select(.name == "filesystem") | .disposition' "$(hunt_dir "${id}")/surfaces.json"
    assert_output "searched"
}

@test "hunt note: a manual search marks a probeless surface searched, and is refused for the rest" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" \
        --surface "filesystem:reachable" \
        --surface "editor-history:reachable:manual" \
        --surface "shell-history:unreachable:not asked" \
        --surface "transcript:unreachable:not asked" \
        --surface "git:unreachable:not asked" \
        --surface "backup:unreachable:no backup surface configured" >/dev/null 2>&1

    local -r surfaces="$(hunt_dir "${id}")/surfaces.json"
    run jq --raw-output 'first(.[] | select(.name == "editor-history")) | .disposition' "${surfaces}"
    assert_output "pending"

    run --separate-stderr hunt note --hunt "${id}" --kind manual-search --surface editor-history \
        'searched Code/User/History and Cursor local history for the stem'
    assert_success

    run jq --raw-output 'first(.[] | select(.name == "editor-history")) | .disposition' "${surfaces}"
    assert_output "searched"

    # a surface that has a probe must be searched by the probe
    run --separate-stderr hunt note --hunt "${id}" --kind manual-search --surface filesystem 'looked around'
    assert_failure 64
    [[ "${stderr}" == *"has a probe"* ]] || fail "a probe surface was marked by hand: ${stderr}"
    [[ "${stderr}" == *"hunt run content --all --any-ext"* ]] ||
        fail "the refusal offers no run: ${stderr}"
}

@test "hunt note: a manual search without a surface is refused" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    run --separate-stderr hunt note --hunt "${id}" --kind manual-search 'searched something'
    assert_failure 64
    [[ "${stderr}" == *"needs --surface"* ]] || fail "no refusal message: ${stderr}"
}

@test "hunt note: a manual surface blocks NOT PROVEN until the search is recorded" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" \
        --surface "filesystem:reachable" \
        --surface "editor-history:reachable:manual" \
        --surface "shell-history:unreachable:not asked" \
        --surface "transcript:unreachable:not asked" \
        --surface "git:unreachable:not asked" \
        --surface "backup:unreachable:no backup surface configured" >/dev/null 2>&1
    sweep_filesystem "${id}"

    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_failure 1
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"editor-history"* ]] || fail "the pending manual surface is not named: ${refusal}"
    [[ "${refusal}" == *"manual-search"* ]] || fail "the refusal does not say how to clear it: ${refusal}"

    hunt note --hunt "${id}" --kind manual-search --surface editor-history 'searched by hand' >/dev/null 2>&1

    run --separate-stderr verdict_at_home --hunt "${id}"
    assert_success
    assert_line --index 0 "NOT PROVEN"
}

@test "hunt note: a journal entry can never mark a surface unreachable" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1

    # backup is on the location-default list, frozen unreachable. A note must
    # not turn it into a searched surface: that would let the hunt claim a pass
    # over ground the gate said could not be reached.
    run --separate-stderr hunt note --hunt "${id}" --kind manual-search --surface backup \
        'looked in the backup drive'
    assert_failure 64
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"frozen as unreachable"* ]] || fail "unexpected refusal: ${refusal}"
    [[ "${refusal}" == *"observation"* ]] || fail "the refusal offers no alternative: ${refusal}"

    run jq --raw-output '[.[] | select(.disposition == "unreachable") | .name] | length' \
        "$(hunt_dir "${id}")/surfaces.json"
    assert_output "5"

    # and a name that is not on the list at all is still refused
    run --separate-stderr hunt note --hunt "${id}" --kind manual-search --surface "service:modal" \
        'asked the dashboard'
    assert_failure 64
    [[ "${stderr}" == *"not on the frozen list"* ]] || fail "unexpected refusal: ${stderr}"
}

@test "hunt show: the journal comes after the audit trail" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt note --hunt "${id}" --kind fork --run 1 'took the names axis first' >/dev/null 2>&1

    run --separate-stderr hunt show --hunt "${id}"
    assert_success
    assert_output --partial "took the names axis first"

    local runs_index journal_index index=0 line
    while IFS= read -r line; do
        case "${line}" in
        "runs:") runs_index="${index}" ;;
        "journal:") journal_index="${index}" ;;
        esac
        index=$((index + 1))
    done <<<"${output}"

    [ -n "${journal_index:-}" ] || fail "hunt show prints no journal section"
    [ "${journal_index}" -gt "${runs_index}" ] || fail "the journal came before the audit trail"
}

function found_hunt() {
    local id
    id=$(hunt new --type location --question "where is the modal app" --needle app --needle modal)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app --needle modal >/dev/null 2>&1
    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" \
        --correction "it was under wip, and the notes copy is the same inode" >/dev/null 2>&1
    hunt verdict --hunt "${id}" >/dev/null 2>&1
    echo "${id}"
}

function gate_executed() {
    hunt gate --hunt "${1}" \
        --surface "filesystem:reachable" \
        --surface "shell-history:reachable" \
        --surface "transcript:reachable" \
        --surface "service:modal:unreachable:remote control plane, not queried by design" \
        --surface "git:unreachable:not asked" \
        --surface "editor-history:unreachable:no probe in this version" \
        --surface "backup:unreachable:not asked"
}

@test "hunt new: a predicate hunt needs a path, and takes it from the hunt that found one" {
    run --separate-stderr hunt new --type predicate --predicate executed \
        --question "was it run" --needle app
    assert_failure 64
    [[ "${stderr}" == *"--path PATH"* ]] || fail "the refusal offers no path flag: ${stderr}"
    [[ "${stderr}" == *"--from-hunt"* ]] || fail "the refusal offers no source hunt: ${stderr}"

    local found predicate_hunt
    found=$(found_hunt)
    predicate_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")

    run jq --raw-output '[.type, .predicate, .path, .from_hunt] | join("|")' \
        "$(hunt_dir "${predicate_hunt}")/hunt.json"
    assert_output "predicate|executed|${HAYSTACK}/wip/app.py|${found}"
}

@test "hunt new: a predicate hunt on a hunt that confirmed nothing is refused" {
    local open_hunt
    open_hunt=$(new_location_hunt)

    run --separate-stderr hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${open_hunt}"
    assert_failure 64
    [[ "${stderr}" == *"confirmed no path"* ]] || fail "unexpected refusal: ${stderr}"
}

@test "hunt gate: a predicate hunt has to name every surface its question needs" {
    local found predicate_hunt
    found=$(found_hunt)
    predicate_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")

    run --separate-stderr hunt gate --hunt "${predicate_hunt}" --surface "filesystem:reachable"
    assert_failure 64
    local -r refusal="${stderr}"
    [[ "${refusal}" == *"predicate has to name 'shell-history'"* ]] || fail "shell-history not required: ${refusal}"
    [[ "${refusal}" == *"predicate has to name 'transcript'"* ]] || fail "transcript not required: ${refusal}"
    [[ "${refusal}" == *"service:<name>"* ]] || fail "the remote surface is not required: ${refusal}"

    run --separate-stderr hunt gate --hunt "${predicate_hunt}" --location-default
    assert_failure 64
    [[ "${stderr}" == *"has to name its surfaces"* ]] || fail "--location-default was accepted: ${stderr}"

    run --separate-stderr gate_executed "${predicate_hunt}"
    assert_success

    run jq --raw-output '[.[] | select(.reachable) | .name] | join(",")' \
        "$(hunt_dir "${predicate_hunt}")/surfaces.json"
    assert_output "filesystem,shell-history,transcript"
}

@test "hunt gate: a catch-all surface is refused and the question told to narrow" {
    local found predicate_hunt
    found=$(found_hunt)
    predicate_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")

    run --separate-stderr hunt gate --hunt "${predicate_hunt}" --surface "other:reachable"
    assert_failure 64
    [[ "${stderr}" == *"is a catch-all"* ]] || fail "the catch-all was not named: ${stderr}"
    [[ "${stderr}" == *"narrow the question"* ]] || fail "the refusal does not say what to do: ${stderr}"
}

@test "hunt verdict: a pending required surface refuses the predicate verdict by name" {
    local found predicate_hunt
    found=$(found_hunt)
    predicate_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")
    gate_executed "${predicate_hunt}" >/dev/null 2>&1

    hunt run shell --hunt "${predicate_hunt}" \
        --zsh-history "${HAYSTACK}/history/zsh_history" --no-bash --needle 'app.py' >/dev/null 2>&1
    hunt run witness --hunt "${predicate_hunt}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${predicate_hunt}"
    assert_failure 1
    assert_output ""
    [[ "${stderr}" == *"transcript: clear it with hunt run transcript"* ]] ||
        fail "the pending surface is not named with its probe: ${stderr}"
}

@test "hunt verdict: PROVEN by a shell event, then by the witness alone, then NOT PROVEN" {
    local found predicate_hunt
    found=$(found_hunt)

    # every surface searched, with the shell history carrying `modal run wip/app.py`
    predicate_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")
    gate_executed "${predicate_hunt}" >/dev/null 2>&1
    hunt run shell --hunt "${predicate_hunt}" \
        --zsh-history "${HAYSTACK}/history/zsh_history" --no-bash --needle 'wip/app.py' >/dev/null 2>&1
    hunt run transcript --hunt "${predicate_hunt}" \
        --store "${HAYSTACK}/transcripts" --needle 'wip/app.py' >/dev/null 2>&1
    hunt run witness --hunt "${predicate_hunt}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${predicate_hunt}"
    assert_success
    assert_line --index 0 "PROVEN"
    assert_output --partial "${HAYSTACK}/wip/app.py was executed"

    run jq --raw-output '[.verdict, .predicate] | join("|")' "$(hunt_dir "${predicate_hunt}")/verdict.json"
    assert_output "PROVEN|executed"

    # the same question with no history line and an empty transcript store:
    # the pycache witness carries it alone
    local -r empty_store="${BATS_TEST_TMPDIR}/no-transcripts"
    mkdir -p "${empty_store}"
    grep --invert-match 'modal run' "${HAYSTACK}/history/zsh_history" >"${HAYSTACK}/history/quiet_history"

    local witness_hunt
    witness_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")
    gate_executed "${witness_hunt}" >/dev/null 2>&1
    hunt run shell --hunt "${witness_hunt}" \
        --zsh-history "${HAYSTACK}/history/quiet_history" --no-bash --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run transcript --hunt "${witness_hunt}" \
        --store "${empty_store}" --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run witness --hunt "${witness_hunt}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1

    run --separate-stderr hunt verdict --hunt "${witness_hunt}"
    assert_success
    assert_line --index 0 "PROVEN"

    run jq --raw-output '[.evidence[] | .type] | unique | join(",")' "$(hunt_dir "${witness_hunt}")/verdict.json"
    assert_output "inference"

    # and with the pycache gone as well, nothing is left to prove it
    rm -rf "${HAYSTACK}/wip/__pycache__"

    local quiet_hunt
    quiet_hunt=$(hunt new --type predicate --predicate executed \
        --question "was it run" --needle app --from-hunt "${found}")
    gate_executed "${quiet_hunt}" >/dev/null 2>&1
    hunt run shell --hunt "${quiet_hunt}" \
        --zsh-history "${HAYSTACK}/history/quiet_history" --no-bash --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run transcript --hunt "${quiet_hunt}" \
        --store "${empty_store}" --needle 'wip/app.py' >/dev/null 2>&1 || true
    hunt run witness --hunt "${quiet_hunt}" --no-user-table "${HAYSTACK}/wip/app.py" >/dev/null 2>&1 || true

    run --separate-stderr hunt verdict --hunt "${quiet_hunt}"
    assert_success
    assert_line --index 0 "NOT PROVEN"
    assert_output --partial "service:modal: unreachable (remote control plane, not queried by design)"

    local forbidden
    for forbidden in "never" "did not" "no evidence" "was not run"; do
        if printf '%s\n' "${output}" | grep --quiet --ignore-case --fixed-strings "${forbidden}"; then
            fail "the NOT PROVEN verdict reads as an absence: ${forbidden}"
        fi
    done
}

@test "hunt verdict: last-touched is proven by the git and stat facts" {
    local found predicate_hunt
    found=$(found_hunt)
    predicate_hunt=$(hunt new --type predicate --predicate last-touched \
        --question "when was it last touched" --needle app --from-hunt "${found}")

    hunt gate --hunt "${predicate_hunt}" \
        --surface "filesystem:reachable" \
        --surface "git:reachable" \
        --surface "transcript:reachable" \
        --surface "shell-history:unreachable:not asked" \
        --surface "editor-history:unreachable:no probe in this version" \
        --surface "backup:unreachable:not asked" >/dev/null 2>&1

    hunt run stat --hunt "${predicate_hunt}" --root "${HAYSTACK}" "${HAYSTACK}/wip/app.py" >/dev/null 2>&1
    hunt run git --hunt "${predicate_hunt}" --repo "${HAYSTACK}/repo" "${HAYSTACK}/repo/kept.md" >/dev/null 2>&1 || true
    hunt run transcript --hunt "${predicate_hunt}" \
        --store "${HAYSTACK}/transcripts" --needle 'wip/app.py' >/dev/null 2>&1 || true

    run --separate-stderr hunt verdict --hunt "${predicate_hunt}"
    assert_success
    assert_line --index 0 "PROVEN"
    assert_output --partial "was last touched"

    run jq --raw-output '[.evidence[] | .type] | unique | sort | join(",")' \
        "$(hunt_dir "${predicate_hunt}")/verdict.json"
    assert_output --partial "fact"
}

@test "hunt dream: the pass is stored byte-exact, and there is one per hunt" {
    local id
    id=$(new_location_hunt)

    # a file rather than a variable, and cmp rather than assert_equal: command
    # substitution eats the trailing newline, which is exactly the byte this
    # test is about
    local -r source="${BATS_TEST_TMPDIR}/pass.md"
    cat >"${source}" <<'PASS'
The wip copy came first. Someone hardlinked it into the notes so the
talk could show it, then forgot which was which. `$HOME` is a red herring.

Nothing here is a finding.
PASS

    hunt dream --hunt "${id}" <"${source}" >/dev/null 2>&1

    local -r stored="$(hunt_dir "${id}")/dream.md"
    [ -f "${stored}" ] || fail "no dream.md"
    cmp --silent "${source}" "${stored}" || fail "dream.md is not byte-exact"

    run --separate-stderr hunt dream --hunt "${id}" <<<"a second story"
    assert_failure 64
    [[ "${stderr}" == *"already has a Dreamer's pass"* ]] || fail "a second pass was accepted: ${stderr}"
    cmp --silent "${source}" "${stored}" || fail "the refused second pass changed dream.md"

    run --separate-stderr hunt dream --hunt "$(new_location_hunt)" </dev/null
    assert_failure 64
    [[ "${stderr}" == *"was empty"* ]] || fail "an empty pass was accepted: ${stderr}"
}

@test "hunt hypothesis: a claim without a falsification test is refused" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt hypothesis --hunt "${id}" --claim "the wip copy came first"
    assert_failure 64
    [[ "${stderr}" == *"--test TEXT is required"* ]] || fail "no refusal: ${stderr}"
    [[ "${stderr}" == *"Dreamer's pass"* ]] || fail "the refusal offers nowhere to put it: ${stderr}"
    [ ! -e "$(hunt_dir "${id}")/hypotheses.jsonl" ] || fail "an untestable claim was recorded"

    run --separate-stderr hunt hypothesis --hunt "${id}" \
        --claim "the wip copy came first." \
        --test "the editor local history for the wip path predates the notes directory."
    assert_success

    run jq --raw-output '[.claim, .test, .status] | join("|")' "$(hunt_dir "${id}")/hypotheses.jsonl"
    assert_output "the wip copy came first.|the editor local history for the wip path predates the notes directory.|open"

    run --separate-stderr hunt hypothesis --hunt "${id}" --claim c --test t --status certain
    assert_failure 64
    [[ "${stderr}" == *"open, refuted or confirmed"* ]] || fail "the status vocabulary is not named: ${stderr}"
}

@test "hunt report: a dream and two hypotheses reach the report, and it still lints" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" \
        --correction "it was under wip, not under notes" >/dev/null 2>&1
    hunt verdict --hunt "${id}" >/dev/null 2>&1

    hunt note --hunt "${id}" --kind fork --run 1 'took the names axis first' >/dev/null 2>&1
    printf 'a story that may well be wrong\n' | hunt dream --hunt "${id}" >/dev/null 2>&1
    hunt hypothesis --hunt "${id}" --claim "the notes copy was made second." \
        --test "the editor local history for the notes path is younger." >/dev/null 2>&1
    hunt hypothesis --hunt "${id}" --claim "a subagent wrote it." \
        --test "a Write tool_use in a subagents transcript names the path." \
        --status confirmed >/dev/null 2>&1

    hunt report --hunt "${id}" >/dev/null 2>&1
    local -r report="$(hunt_dir "${id}")/report.md"

    run grep --count 'share inode' "${report}"
    assert_output "1"

    run grep --count 'Test: ' "${report}"
    assert_output "2"

    run grep --count 'dream.md, verbatim and unread by this report' "${report}"
    assert_output "1"

    # the Dreamer's own words never reach the report
    run grep --count 'a story that may well be wrong' "${report}"
    assert_failure

    run grep --count 'took the names axis first' "${report}"
    assert_output "1"

    run grep --count --line-regexp -- '---' "${report}"
    assert_failure

    if ! command -v markdownlint-cli2 >/dev/null 2>&1; then
        skip "markdownlint-cli2 is not installed"
    fi
    local config=""
    if [ -f "${HOME}/.markdownlint.yaml" ]; then
        config="--config ${HOME}/.markdownlint.yaml"
    fi
    # shellcheck disable=SC2086
    run markdownlint-cli2 ${config} "${report}"
    assert_success
    assert_output --partial "0 issues"
}

@test "hunt report: there is no flag that puts the Dreamer's pass into the report" {
    run --separate-stderr hunt report --include-dream
    assert_failure
    refute_output --partial "include-dream"

    run bash -c "grep --count -- 'include-dream' '${SKILL_ROOT}/scripts/hunt.bash' '${SKILL_ROOT}/scripts/jq/report.jq'"
    assert_failure
}

@test "hunt hypothesis: the same claim recorded again updates in place instead of appending" {
    local id
    id=$(new_location_hunt)
    hunt hypothesis --hunt "${id}" --claim "the notes copy was made second." \
        --test "the editor local history for the notes path is younger." >/dev/null 2>&1

    # a status change alone keeps the recorded test
    run --separate-stderr hunt hypothesis --hunt "${id}" --claim "the notes copy was made second." --status refuted
    assert_success

    local -r file="$(hunt_dir "${id}")/hypotheses.jsonl"
    run bash -c "grep --count '' '${file}'"
    assert_output "1"
    run jq --raw-output '[.status, .test] | join("|")' "${file}"
    assert_output "refuted|the editor local history for the notes path is younger."

    # a new claim still appends, and still needs its test
    run --separate-stderr hunt hypothesis --hunt "${id}" --claim "another claim." --status open
    assert_failure 64
    hunt hypothesis --hunt "${id}" --claim "another claim." --test "its test." >/dev/null 2>&1
    run bash -c "grep --count '' '${file}'"
    assert_output "2"
}

@test "hunt run: a flag the caller passes replaces the declared one, and the departure is journaled" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --dir .local --ext md >/dev/null 2>&1

    run --separate-stderr hunt run content --hunt "${id}" --needle migration --all --ext txt
    assert_success

    local -r directory=$(hunt_dir "${id}")
    run jq --raw-output '.argv | join(" ")' "${directory}/runs/001-content.meta.json"
    assert_output --partial "--root ${HAYSTACK}"
    refute_output --partial "--dir .local"
    refute_output --partial "--ext md"
    assert_output --partial "--all"
    assert_output --partial "--ext txt"

    run jq --raw-output '[.kind, (.run | tostring), .text] | join("|")' "${directory}/journal.jsonl"
    assert_output --partial "fork|001|"
    assert_output --partial "--all"
    assert_output --partial "--ext txt"
    assert_output --partial "declared"

    # a run that follows the declaration journals nothing
    run --separate-stderr hunt run content --hunt "${id}" --needle migration
    assert_success
    run bash -c "grep --count '' '${directory}/journal.jsonl'"
    assert_output "1"
}

@test "hunt --help: names all three verdicts, and a journal confirmation carries no article" {
    run --separate-stderr hunt --help
    [[ "${stderr}" == *"FOUND, PROVEN or NOT PROVEN"* ]] || fail "the usage text does not name the three verdicts: ${stderr}"

    local id
    id=$(new_location_hunt)
    run --separate-stderr hunt note --hunt "${id}" --kind observation 'the tree is filed by client'
    assert_success
    [[ "${stderr}" == *"kind observation"* ]] || fail "confirmation wording: ${stderr}"
    [[ "${stderr}" != *"as a observation"* ]] || fail "the article survived: ${stderr}"
}

@test "hunt confirm: a set of paths is confirmed in one stat run, and FOUND reports the count" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle migration >/dev/null 2>&1

    local -r a="${HAYSTACK}/projects/alpha/.local/plans/migration-rollback.md"
    local -r b="${HAYSTACK}/projects/alpha/.local/plans/migration-notes.txt"
    run --separate-stderr hunt confirm --hunt "${id}" "${a}" "${b}" --correction "two files, not one"
    assert_success

    local -r directory=$(hunt_dir "${id}")
    run jq --raw-output '.confirmed | [.path, (.paths | length | tostring), .run] | join("|")' "${directory}/hunt.json"
    assert_output "${a}|2|002"

    # one run carries the facts of both paths
    run jq --raw-output --slurp '[.[] | select(.type == "fact" and .key == "inode") | .path] | join(",")' \
        "${directory}/runs/002-stat.jsonl"
    assert_output "${a},${b}"

    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "FOUND"
    assert_output --partial "the needle is 2 paths"
    assert_output --partial "${a}"

    run jq --raw-output '.paths | length' "${directory}/verdict.json"
    assert_output "2"
}

@test "hunt confirm: a set with an unreadable member confirms nothing" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1

    run --separate-stderr hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" "${HAYSTACK}/nowhere.py"
    assert_failure 1
    [[ "${stderr}" == *"nowhere.py"* ]] || fail "the unreadable member is not named: ${stderr}"
    run jq --raw-output '.confirmed | tostring' "$(hunt_dir "${id}")/hunt.json"
    assert_output "null"
}

@test "hunt gate: --location-default --with opts a surface in, and refuses what cannot be reached" {
    local id
    id=$(new_location_hunt)

    run --separate-stderr hunt gate --hunt "${id}" --location-default --with git --with editor-history
    assert_success

    local -r file="$(hunt_dir "${id}")/surfaces.json"
    run jq --raw-output '.[] | select(.name == "git") | [.name, (.reachable | tostring), .plan, .disposition] | join("|")' "${file}"
    assert_output "git|true|probe|pending"
    run jq --raw-output '.[] | select(.name == "editor-history") | [(.reachable | tostring), .plan] | join("|")' "${file}"
    assert_output "true|manual"
    run jq --raw-output '[.[] | select(.reachable | not) | .name] | join(",")' "${file}"
    assert_output "shell-history,transcript,backup"

    # FOUND is decided ahead of the pending check, so an opted-in surface
    # bounds a NOT PROVEN without holding up a confirmed path
    hunt run names --hunt "${id}" --root "${HAYSTACK}" --needle app >/dev/null 2>&1
    hunt confirm --hunt "${id}" "${HAYSTACK}/wip/app.py" --correction "under wip" >/dev/null 2>&1
    run --separate-stderr hunt verdict --hunt "${id}"
    assert_success
    assert_line --index 0 "FOUND"

    local other
    other=$(new_location_hunt)
    run --separate-stderr hunt gate --hunt "${other}" --location-default --with service:notion
    assert_failure 64
    [[ "${stderr}" == *"service:notion"* ]] || fail "the refusal does not name the surface: ${stderr}"
    run --separate-stderr hunt gate --hunt "${other}" --location-default --with nonsense
    assert_failure 64
    [ ! -e "$(hunt_dir "${other}")/surfaces.json" ] || fail "a refused gate still froze a list"
}

@test "hunt declare: --exclude-nested-repos is carried into every run and recorded in its argv" {
    local id
    id=$(new_location_hunt)
    hunt gate --hunt "${id}" --location-default >/dev/null 2>&1
    hunt declare --hunt "${id}" --root "${HAYSTACK}" --dir .local --ext md --exclude-nested-repos >/dev/null 2>&1

    run --separate-stderr hunt run content --hunt "${id}" --needle migration
    assert_success
    run jq --raw-output '.argv | join(" ")' "$(hunt_dir "${id}")/runs/001-content.meta.json"
    assert_output --partial "--exclude-nested-repos"
    run jq --raw-output '.declared.exclude_nested_repos' "$(hunt_dir "${id}")/hunt.json"
    assert_output "true"
}
