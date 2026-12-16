#!/usr/bin/env bats

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup_file() {
    load 'test_helper'
    find_needle_test_setup
}

# No bash script sits between the fixture and the program under test: the
# whole point of moving jq into files is that it can be exercised directly.
# Runs a shipped program from its file, which is how hunt and the probes run
# it. Records or an argument object arrive on stdin.
function jq_file() {
    local -r name="${1}"
    shift
    jq --library-path "${SKILL_ROOT}/scripts/jq" --compact-output \
        --from-file "${SKILL_ROOT}/scripts/jq/${name}.jq" "${@}"
}

# verdict.jq reads HOME to decide whether a run's root reaches the home
# directory, which is one of the axes a pass must have at its widest before it
# may clear the filesystem. The fixtures are rooted at /w, so the tests declare
# a home inside that tree rather than inheriting the developer's own and then
# passing or failing by accident.
function jq_verdict() {
    HOME=/w jq --library-path "${SKILL_ROOT}/scripts/jq" --compact-output \
        --from-file "${SKILL_ROOT}/scripts/jq/verdict.jq"
}

function jq_program() {
    local -r program="${1}"
    shift
    jq --library-path "${SKILL_ROOT}/scripts/jq" --compact-output "${program}" "${@}"
}

@test "lib.jq: the type predicates select one record each from the seven" {
    run jq_program 'include "lib"; [.[] | select(is_hit)] | length' \
        --slurp "${FIXTURES}/records/all-types.jsonl"
    assert_success
    assert_output "1"
}

@test "lib.jq: each of the seven predicates matches exactly its own record" {
    local predicate
    for predicate in is_haystack is_hit is_fact is_event is_orienteering is_inference is_reason; do
        run jq_program "include \"lib\"; [.[] | select(${predicate})] | length" \
            --slurp "${FIXTURES}/records/all-types.jsonl"
        assert_success
        assert_output "1"
    done
}

@test "lib.jq: by_register puts the inference in 2, the rest in 1, and nothing in 3" {
    run jq_program 'include "lib"; by_register | map_values(length)' \
        --slurp "${FIXTURES}/records/all-types.jsonl"
    assert_success
    assert_output '{"1":6,"2":1}'

    run jq_program 'include "lib"; by_register | has("3")' \
        --slurp "${FIXTURES}/records/all-types.jsonl"
    assert_output "false"

    run jq_program 'include "lib"; by_register["2"][0].type' \
        --slurp "${FIXTURES}/records/all-types.jsonl"
    assert_output '"inference"'
}

@test "lib.jq: surfaces_pending names only the pending surfaces" {
    run jq_program 'include "lib"; surfaces_pending' "${FIXTURES}/surfaces/frozen.json"
    assert_success
    assert_output '["shell-history","transcript","editor-history"]'

    run jq_program 'include "lib"; surfaces_reachable' "${FIXTURES}/surfaces/frozen.json"
    assert_output '["filesystem","shell-history","transcript","editor-history"]'

    run jq_program 'include "lib"; surfaces_unreachable' "${FIXTURES}/surfaces/frozen.json"
    assert_output '["git","backup","service:modal"]'
}

@test "lib.jq: surface_mark changes one entry and leaves every other byte-identical" {
    local before after
    before=$(jq --compact-output '.' "${FIXTURES}/surfaces/frozen.json")
    after=$(jq_program 'include "lib"; surface_mark("transcript"; "searched")' \
        "${FIXTURES}/surfaces/frozen.json")

    local -r changed=$(diff <(printf '%s\n' "${before}" | jq '.[]') <(printf '%s\n' "${after}" | jq '.[]') | grep --count '^[<>]' || true)
    assert_equal "${changed}" "2"

    run jq_program 'include "lib"; surface_mark("transcript"; "searched") | surface_entry("transcript").disposition' \
        "${FIXTURES}/surfaces/frozen.json"
    assert_output '"searched"'

    run jq_program 'include "lib"; surface_mark("nosuch"; "searched") == .' \
        "${FIXTURES}/surfaces/frozen.json"
    assert_output "true"
}

@test "haystack.jq: every key is present, an absent one as null, and ts is ISO 8601 UTC" {
    local -r input='{"probe":"probe-names","surface":"filesystem","roots":["/w"],"prunes":[".git"],"extensions":["md"],"directories":3,"files":12}'

    local record
    record=$(printf '%s' "${input}" | jq_file haystack)

    run jq --raw-output '.type' <<<"${record}"
    assert_output "haystack"

    local key
    for key in type probe surface ts roots prunes ignore_files extensions newer_than older_than directories files; do
        run jq --exit-status --arg k "${key}" 'has($k)' <<<"${record}"
        assert_success
        assert_output "true"
    done

    run jq --raw-output '.ignore_files, .newer_than, .older_than | tostring' <<<"${record}"
    assert_output --partial "null"

    run jq --raw-output '[.roots[0], (.directories | tostring), (.files | tostring)] | join(",")' <<<"${record}"
    assert_output "/w,3,12"

    run jq --exit-status '.ts | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")' <<<"${record}"
    assert_success

    run jq --raw-output '.ts' <<<"${record}"
    assert_output --partial "$(date -u +%Y-%m-%d)"
}

@test "haystack.jq: a caller-supplied ts is kept, so a recorded run replays identically" {
    local record
    record=$(printf '%s' '{"probe":"p","surface":"filesystem","ts":"2026-09-01T09:08:07Z"}' | jq_file haystack)

    run jq --raw-output '.ts' <<<"${record}"
    assert_output "2026-09-01T09:08:07Z"
}

@test "jq-compile.bash: every shipped program compiles, a broken one fails with its name" {
    run "${FIND_NEEDLE_TEST_DIR}/jq-compile.bash"
    assert_success

    local broken="${BATS_TEST_TMPDIR}/broken"
    mkdir -p "${broken}"
    cp "${SKILL_ROOT}/scripts/jq/lib.jq" "${broken}/lib.jq"
    printf 'include "lib";\n[.[] | select(is_hit\n' >"${broken}/wrong.jq"

    run "${FIND_NEEDLE_TEST_DIR}/jq-compile.bash" "${broken}"
    assert_failure
    assert_output --partial "wrong.jq"
}

@test "jq-compile.bash: a program whose runtime fails is not a compile error" {
    local dir="${BATS_TEST_TMPDIR}/runtime"
    mkdir -p "${dir}"
    cp "${SKILL_ROOT}/scripts/jq/lib.jq" "${dir}/lib.jq"
    # exits 5 on null input, which a plain "exit 0" check would call broken
    printf 'include "lib";\n.[] | .path\n' >"${dir}/iterates.jq"

    run "${FIND_NEEDLE_TEST_DIR}/jq-compile.bash" "${dir}"
    assert_success
}

@test "inline-jq.bash: the shipped scripts are clean, a violating call trips it" {
    run "${FIND_NEEDLE_TEST_DIR}/inline-jq.bash"
    assert_success

    local offender="${BATS_TEST_TMPDIR}/offender.bash"
    cat >"${offender}" <<'OFFENDER'
#!/usr/bin/env bash
function bad() {
    jq --compact-output '[.[] | select(.type == "hit")] | length' "${1}"
}
OFFENDER

    run "${FIND_NEEDLE_TEST_DIR}/inline-jq.bash" "${offender}"
    assert_failure
    assert_output --partial "offender.bash"
    assert_output --partial "select("

    local spanner="${BATS_TEST_TMPDIR}/spanner.bash"
    cat >"${spanner}" <<'SPANNER'
#!/usr/bin/env bash
function spans() {
    jq --raw-output '
        .foo
    ' "${1}"
}
SPANNER

    run "${FIND_NEEDLE_TEST_DIR}/inline-jq.bash" "${spanner}"
    assert_failure
    assert_output --partial "spanner.bash"

    local allowed="${BATS_TEST_TMPDIR}/allowed.bash"
    cat >"${allowed}" <<'ALLOWED'
#!/usr/bin/env bash
function packs() {
    jq --null-input --compact-output --arg a "${1}" '$ARGS.named'
}
ALLOWED

    run "${FIND_NEEDLE_TEST_DIR}/inline-jq.bash" "${allowed}"
    assert_success
}

@test "surfaces.jq and render.jq refuse an operation they do not have, by name" {
    run bash -c "printf '{\"op\":\"nonsense\"}' | jq --library-path '${SKILL_ROOT}/scripts/jq' --from-file '${SKILL_ROOT}/scripts/jq/surfaces.jq'"
    assert_failure 5
    assert_output --partial "no operation 'nonsense'"

    run bash -c "printf '[{\"probe\":\"nonsense\"}]' | jq --library-path '${SKILL_ROOT}/scripts/jq' --from-file '${SKILL_ROOT}/scripts/jq/render.jq'"
    assert_failure 5
    assert_output --partial "no table for probe nonsense"
}

@test "render.jq blames an empty run on the run, not on a missing table" {
    run bash -c "printf '[]' | jq --library-path '${SKILL_ROOT}/scripts/jq' --from-file '${SKILL_ROOT}/scripts/jq/render.jq'"
    assert_failure 5
    assert_output --partial "no records"
}

@test "verdict.jq: a NOT PROVEN decision carries the frozen list already rendered" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/not-proven.json")

    run jq --raw-output '.surface_lines | length' <<<"${decided}"
    assert_output "7"

    # the swept root is named, because "searched" alone does not say what
    # ground was covered and the root is the narrowing that survives every
    # other axis being at its widest
    run jq --raw-output '.surface_lines[0]' <<<"${decided}"
    assert_output "  filesystem: searched (swept from /w)"

    run jq --raw-output '.swept_roots | join(",")' <<<"${decided}"
    assert_output "/w"

    run jq --raw-output '.surface_lines[6]' <<<"${decided}"
    assert_output "  service:modal: unreachable (remote control plane, not queried by design)"
}

@test "verdict.jq: a confirmed path whose stat run succeeded is FOUND" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/found.json")

    run jq --raw-output '[.verdict, .path, .facts_run] | join("|")' <<<"${decided}"
    assert_output "FOUND|/w/wip/app.py|002"
}

@test "verdict.jq: nothing confirmed and every surface accounted for is NOT PROVEN" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/not-proven.json")

    run jq --raw-output '.verdict' <<<"${decided}"
    assert_output "NOT PROVEN"

    run jq --raw-output '.surfaces | length' <<<"${decided}"
    assert_output "7"

    run jq --raw-output '.statement' <<<"${decided}"
    assert_output --partial "bounded to the surfaces listed"
}

@test "verdict.jq: a reachable surface still pending refuses the verdict and names it" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/pending.json")

    run jq --raw-output '.verdict | tostring' <<<"${decided}"
    assert_output "null"

    run jq --raw-output '.refused | join(",")' <<<"${decided}"
    assert_output "editor-history,transcript"

    run jq --raw-output '.refused_reason' <<<"${decided}"
    assert_output "reachable surfaces still pending"
}

@test "verdict.jq: an unreachable surface with no reason refuses the verdict" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/reasonless.json")

    run jq --raw-output '[(.verdict | tostring), .refused_reason, (.refused | join(","))] | join("|")' <<<"${decided}"
    assert_output "null|unreachable without reason|git"
}

@test "verdict.jq: the verdict vocabulary carries no negative sentence" {
    run grep --count --extended-regexp 'did not|never|no evidence|nothing (was )?found|absent' \
        "${SKILL_ROOT}/scripts/jq/verdict.jq"
    assert_failure
    assert_output "0"
}

@test "report.jq: the first line of a FOUND report is the verdict, not a title" {
    local report
    report=$(jq_file report --raw-output <"${FIXTURES}/hunts/found.json")

    run bash -c "printf '%s\n' '${report}' | head --lines=1"
    assert_output "Verdict: FOUND"

    run bash -c "printf '%s\n' '${report}' | grep '^## ' | head --lines=1"
    assert_output "## Register 1: facts"
}

@test "report.jq: the sections come in register order, facts before any inference" {
    local headings
    headings=$(jq_file report --raw-output <"${FIXTURES}/hunts/found.json" | grep '^## ')

    run printf '%s\n' "${headings}"
    assert_line --index 0 "## Register 1: facts"
    assert_line --index 1 "## Register 2: inferences"
    assert_line --index 2 "## Register 3: hypotheses"
    assert_line --index 3 "## Corrections"
    assert_line --index 4 "## Surfaces searched, and the bounds of the search"
    assert_line --index 5 "## Audit trail"
    assert_line --index 6 "## Journal"
}

@test "report.jq: the frozen list has one row per surface with its disposition and reason" {
    local report
    report=$(jq_file report --raw-output <"${FIXTURES}/hunts/not-proven.json")

    run bash -c "printf '%s\n' '${report}' | grep --count '^| service:modal | false | unreachable | remote control plane'"
    assert_output "1"

    run bash -c "printf '%s\n' '${report}' | grep --count --extended-regexp '^\| [a-z:-]+ \| (true|false) \|'"
    assert_output "7"

    # a false must read as false, not as an empty cell
    run bash -c "printf '%s\n' '${report}' | grep --count '^| filesystem | true | searched |'"
    assert_output "1"
}

@test "report.jq: the audit trail lists runs in order with argv in backticks and an exit code" {
    local report
    report=$(jq_file report --raw-output <"${FIXTURES}/hunts/found.json")

    run bash -c "printf '%s\n' '${report}' | grep '^| 00' | head --lines=1"
    assert_output --partial "| 001 | names | filesystem | 0 |"
    assert_output --partial '`/s/probe-names.bash --needle app'

    run bash -c "printf '%s\n' '${report}' | grep --count '^| 002 | stat '"
    assert_output "1"
}

@test "report.jq: the sections 200m-5pcz fills exist already and read 'none recorded'" {
    local report
    report=$(jq_file report --raw-output <"${FIXTURES}/hunts/not-proven.json")

    local section
    for section in "Register 2: inferences" "Register 3: hypotheses" "Journal"; do
        run bash -c "printf '%s\n' '${report}' | grep --after-context=2 '^## ${section}$' | grep --count 'none recorded'"
        assert_output "1"
    done
}

@test "report.jq: no register 1 section carries inference wording" {
    local facts
    facts=$(jq_file report --raw-output <"${FIXTURES}/hunts/found.json" |
        sed --quiet '/^## Register 1/,/^## Register 2/p')

    local forbidden
    for forbidden in "same file" "one artifact" "probably" "likely" "suggests"; do
        if printf '%s\n' "${facts}" | grep --quiet --ignore-case --fixed-strings "${forbidden}"; then
            fail "register 1 carries inference wording: ${forbidden}"
        fi
    done
}

@test "verdict.jq: a shell event naming the path proves the predicate" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/proven-event.json")

    run jq --raw-output '[.verdict, .predicate, .path, .facts_run] | join("|")' <<<"${decided}"
    assert_output "PROVEN|executed|/w/wip/app.py|001"

    run jq --raw-output '.evidence[0] | [.type, .surface, .matched_on] | join("|")' <<<"${decided}"
    assert_output "event|shell-history|tail"

    run jq --raw-output '.statement' <<<"${decided}"
    assert_output --partial "/w/wip/app.py was executed"
    assert_output --partial "run 001"
}

@test "verdict.jq: a high-confidence inference proves it alone, a medium one never does" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/proven-witness.json")

    run jq --raw-output '[.verdict, (.evidence | length | tostring), .evidence[0].type] | join("|")' <<<"${decided}"
    assert_output "PROVEN|1|inference"

    run jq --raw-output '.evidence[0].confidence' <<<"${decided}"
    assert_output "high"

    decided=$(jq_verdict <"${FIXTURES}/verdicts/predicate-medium.json")
    run jq --raw-output '.verdict' <<<"${decided}"
    assert_output "NOT PROVEN"
}

@test "verdict.jq: every required surface searched and no evidence is NOT PROVEN with the list" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/predicate-not-proven.json")

    run jq --raw-output '.verdict' <<<"${decided}"
    assert_output "NOT PROVEN"

    run jq --raw-output '.surfaces | length' <<<"${decided}"
    assert_output "7"

    run jq --raw-output 'first(.surface_lines[] | select(contains("service:modal")))' <<<"${decided}"
    assert_output "  service:modal: unreachable (remote control plane, not queried by design)"
}

@test "verdict.jq: the same basename in another directory is not evidence about this one" {
    local decided
    decided=$(jq_verdict <"${FIXTURES}/verdicts/predicate-wrong-dir.json")

    run jq --raw-output '.verdict' <<<"${decided}"
    assert_output "PROVEN"

    # the shell event is discarded and only the witness inference survives
    run jq --raw-output '[.evidence[] | .type] | join(",")' <<<"${decided}"
    assert_output "inference"
}

@test "report.jq: register 2 leads with the one inference the report makes itself" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Register 2/,/^## Register 3/p')

    run grep --max-count=1 '^- ' <<<"${section}"
    assert_output --partial "share inode 96399629 and are one artifact reached two ways, not two files"
    assert_output --partial "from the inode and colinked_path facts of run 002"
}

@test "report.jq: the same-artifact inference refuses a directory and a path that is its own sibling" {
    local as_directory own_sibling
    # kind dir beside the colinked fact: a directory's link count is not hardlinking
    as_directory=$(jq --compact-output '.runs[1].records += [{
        type: "fact", probe: "probe-stat", surface: "filesystem",
        path: "/w/wip/app.py", key: "kind", value: "dir"}]' "${FIXTURES}/hunts/full.json")
    local section
    section=$(jq_file report --raw-output <<<"${as_directory}" |
        sed --quiet '/^## Register 2/,/^## Register 3/p')
    run grep --count 'one artifact' <<<"${section}"
    assert_output "0"

    # the sibling is the path spelled another way
    own_sibling=$(jq --compact-output '(.runs[1].records[] | select(.key == "colinked_path") | .value)
        |= "/W/wip/app.py"' "${FIXTURES}/hunts/full.json")
    section=$(jq_file report --raw-output <<<"${own_sibling}" |
        sed --quiet '/^## Register 2/,/^## Register 3/p')
    run grep --count 'one artifact' <<<"${section}"
    assert_output "0"
}

@test "report.jq: a run with more hits than the cap prints the cap and says what was omitted" {
    local widened
    widened=$(jq --compact-output '.runs[0].records += [range(40) | {
        type: "hit", probe: "probe-names", surface: "filesystem",
        path: "/w/many/\(.).md", kind: "file", distinct: 1, of: 1, rank: (. + 3)}]' \
        "${FIXTURES}/hunts/full.json")

    local section
    section=$(jq_file report --raw-output <<<"${widened}" |
        sed --quiet '/^### Run 001/,/^### Run 002/p')

    run grep --count '^| /w/' <<<"${section}"
    assert_output "25"
    run grep --count 'rows omitted; the full set is in the run' <<<"${section}"
    assert_output "1"
    [[ "${section}" == *"16 rows omitted"* ]] || fail "the omission line does not carry the count: ${section}"
}

@test "report.jq: a witness inference renders with its confidence and the facts under it" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Register 2/,/^## Register 3/p')

    run grep --count 'high confidence, run 003' <<<"${section}"
    assert_output "1"

    run grep --count '^  - rests on the ' <<<"${section}"
    assert_output "2"
}

@test "report.jq: register 3 renders each hypothesis with its test, and no line of the dream" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Register 3/,/^## Corrections/p')

    run grep --count 'Test: ' <<<"${section}"
    assert_output "2"

    run grep --count 'Status: open\.' <<<"${section}"
    assert_output "1"

    run grep --count 'Status: confirmed\.' <<<"${section}"
    assert_output "1"

    # a pointer to dream.md and nothing out of it
    run grep --count 'dream.md, verbatim and unread by this report' <<<"${section}"
    assert_output "1"
}

@test "report.jq: the corrections have their own heading, and none reads 'none recorded'" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Corrections/,/^## Surfaces/p')

    run grep --count '^- it was never under notes/' <<<"${section}"
    assert_output "1"

    # and with none recorded the heading survives with the placeholder
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/not-proven.json" |
        sed --quiet '/^## Corrections/,/^## Surfaces/p')
    run grep --count 'none recorded' <<<"${section}"
    assert_output "1"
}

@test "report.jq: the journal renders in time order with its kinds" {
    local entries
    entries=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Journal/,$p' | grep '^- ')

    run head --lines=1 <<<"${entries}"
    assert_output --partial "10:01:00Z decision: started with the names axis"

    run tail --lines=1 <<<"${entries}"
    assert_output --partial "10:04:30Z observation (run 002): two hits at identical scores"

    run grep --count '^- ' <<<"${entries}"
    assert_output "3"
}

@test "report.jq: the section order is exactly the eight, in register order" {
    local headings
    headings=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" | grep '^## ')

    run printf '%s\n' "${headings}"
    assert_line --index 0 "## Register 1: facts"
    assert_line --index 1 "## Register 2: inferences"
    assert_line --index 2 "## Register 3: hypotheses"
    assert_line --index 3 "## Corrections"
    assert_line --index 4 "## Surfaces searched, and the bounds of the search"
    assert_line --index 5 "## Audit trail"
    assert_line --index 6 "## Journal"
}

@test "report.jq: no inference wording leaks into register 1" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Register 1/,/^## Register 2/p')

    local forbidden
    for forbidden in "same file" "one artifact" "probably" "likely" "suggests" "confidence"; do
        if grep --quiet --ignore-case --fixed-strings "${forbidden}" <<<"${section}"; then
            fail "register 1 carries inference wording: ${forbidden}"
        fi
    done
}

@test "report.jq: a run that produced no facts is absent from register 1" {
    local section
    section=$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json" |
        sed --quiet '/^## Register 1/,/^## Register 2/p')

    # runs 001 and 002 carry hits and facts; run 003 is the witness pass and
    # everything it found is register 2
    run grep --count '^### Run ' <<<"${section}"
    assert_output "2"

    run grep --count '^### Run 003' <<<"${section}"
    assert_failure

    # it is still in the audit trail, so nothing hides the fact that it ran
    run grep --count '^| 003 | witness ' \
        <<<"$(jq_file report --raw-output <"${FIXTURES}/hunts/full.json")"
    assert_output "1"
}
