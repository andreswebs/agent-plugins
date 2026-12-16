#!/usr/bin/env bats

# The mechanical half of the docs' definition of done: every flag and every
# subcommand the prose names in backticks has to exist. Prose that describes a
# flag nobody implemented is how a skill starts lying to the agent that loads
# it.

# `run --separate-stderr` needs it
bats_require_minimum_version 1.5.0

bats_load_library 'bats-support'
bats_load_library 'bats-assert'

setup_file() {
    load 'test_helper'
    find_needle_test_setup

    DOCS_HELP="${BATS_FILE_TMPDIR}/help.txt"
    : >"${DOCS_HELP}"
    "${BATS_TEST_DIRNAME}/../scripts/hunt.bash" --help >>"${DOCS_HELP}" 2>&1 || true
    # step zero's command is not a probe, and the prose names its flags too
    "${BATS_TEST_DIRNAME}/../scripts/find-needle.bash" --help >>"${DOCS_HELP}" 2>&1 || true
    local probe
    for probe in "${BATS_TEST_DIRNAME}/../scripts"/probe-*.bash; do
        "${probe}" --help >>"${DOCS_HELP}" 2>&1 || true
    done
    export DOCS_HELP

    DOCS=(
        "${BATS_TEST_DIRNAME}/../SKILL.md"
        "${BATS_TEST_DIRNAME}/../references/registers.md"
        "${BATS_TEST_DIRNAME}/../references/surfaces.md"
        "${BATS_TEST_DIRNAME}/../references/recovery.md"
        "${BATS_TEST_DIRNAME}/../references/words.md"
        "${BATS_TEST_DIRNAME}/../references/step-zero.md"
    )
    export DOCS_LIST="${DOCS[*]}"
}

setup() {
    load 'test_helper'
    find_needle_test_setup
    # shellcheck disable=SC2206
    DOCS=(${DOCS_LIST})
}

@test "docs: the six files exist and SKILL.md stays inside its budget" {
    local doc
    for doc in "${DOCS[@]}"; do
        [ -f "${doc}" ] || fail "missing documentation file: ${doc}"
    done

    # The budget is per step, not absolute: it was two hundred lines over eight
    # steps, and the flow gained step zero. Density is what this guards, so the
    # ceiling moved with the step count rather than forcing prose that is
    # already dense to be compressed further.
    local lines
    lines=$(wc -l <"${DOCS[0]}" | tr -d ' ')
    [ "${lines}" -lt 225 ] || fail "SKILL.md is ${lines} lines; move a section to a reference"
}

@test "docs: every flag the prose names in backticks is a flag something parses" {
    local flags
    flags=$(grep --only-matching --extended-regexp '`--[a-z][a-z-]*' "${DOCS[@]}" |
        sed 's/^.*`//' | sort --unique)

    [ -n "${flags}" ] || fail "the documentation names no flags at all"

    local flag missing=()
    while IFS= read -r flag; do
        [ -n "${flag}" ] || continue
        grep --quiet --fixed-strings -- "${flag}" "${DOCS_HELP}" || missing+=("${flag}")
    done <<<"${flags}"

    [ "${#missing[@]}" -eq 0 ] || fail "the docs name flags no --help prints: ${missing[*]}"
}

@test "docs: every hunt subcommand the prose names is one hunt dispatches" {
    local dispatched
    dispatched=$(grep --extended-regexp '^ +[a-z|-]+\)$' "${BATS_TEST_DIRNAME}/../scripts/hunt.bash" |
        tr --delete ' )' | tr '|' '\n' | sort --unique)

    local named
    named=$(grep --only-matching --extended-regexp 'hunt\.bash [a-z]+|`hunt [a-z]+' "${DOCS[@]}" |
        sed --regexp-extended 's/^.*(hunt\.bash|`hunt) //' | sort --unique)

    [ -n "${named}" ] || fail "the documentation names no subcommands at all"

    local subcommand missing=()
    while IFS= read -r subcommand; do
        [ -n "${subcommand}" ] || continue
        printf '%s\n' "${dispatched}" | grep --quiet --line-regexp --fixed-strings -- "${subcommand}" ||
            missing+=("${subcommand}")
    done <<<"${named}"

    [ "${#missing[@]}" -eq 0 ] || fail "the docs name subcommands hunt does not dispatch: ${missing[*]}"
}

@test "docs: every probe the prose names is installed" {
    local named
    named=$(grep --only-matching --extended-regexp '`probe-[a-z]+' "${DOCS[@]}" |
        sed 's/^.*`//' | sort --unique)

    local probe missing=()
    while IFS= read -r probe; do
        [ -n "${probe}" ] || continue
        [ -x "${BATS_TEST_DIRNAME}/../scripts/${probe}.bash" ] || missing+=("${probe}")
    done <<<"${named}"

    [ "${#missing[@]}" -eq 0 ] || fail "the docs name probes that are not installed: ${missing[*]}"
}

@test "docs: step zero's command is installed, and no surface is outside the vocabulary" {
    # It was deleted once, and restoring it as a front end is the point: the
    # prose may name it again only while the script it names actually exists.
    if grep --recursive --quiet --fixed-strings 'find-needle.bash' "${DOCS[@]}"; then
        [ -x "${SKILL_ROOT}/scripts/find-needle.bash" ] ||
            fail "the docs name find-needle.bash and it is not installed"
    fi

    local vocabulary
    vocabulary=$(printf '{"op":"vocabulary"}' |
        jq --library-path "${SKILL_ROOT}/scripts/jq" \
            --from-file "${SKILL_ROOT}/scripts/jq/surfaces.jq" | jq --raw-output '.[]')

    # every backticked surface-shaped token in the docs is in the vocabulary
    local named token
    # the backticks are markdown, not command substitution
    # shellcheck disable=SC2016
    named=$(grep --only-matching --extended-regexp '`(filesystem|shell-history|editor-history|transcript|git|backup)`' \
        "${DOCS[@]}" | tr --delete '`' | sed 's/^.*://' | sort --unique)

    while IFS= read -r token; do
        [ -n "${token}" ] || continue
        printf '%s\n' "${vocabulary}" | grep --quiet --line-regexp --fixed-strings -- "${token}" ||
            fail "the docs name a surface outside the vocabulary: ${token}"
    done <<<"${named}"
}

@test "docs: no em dash, no emoji, no absolute path" {
    local doc
    for doc in "${DOCS[@]}"; do
        if grep --quiet '—' "${doc}" || grep --quiet '–' "${doc}"; then
            fail "${doc} contains an em or en dash"
        fi
        if grep --quiet --extended-regexp '/(Users|home)/[a-z]' "${doc}"; then
            fail "${doc} contains an absolute path"
        fi
        # any codepoint above the Latin-1 range, which is where the emoji are
        if LC_ALL=C grep --quiet --perl-regexp '[\xf0-\xf4]' "${doc}"; then
            fail "${doc} contains an emoji"
        fi
    done
}

@test "docs: the frontmatter keeps its trigger phrases and adds the predicate one" {
    local -r skill="${DOCS[0]}"

    run head --lines=1 "${skill}"
    assert_output -- "---"

    run grep --count '^name: find-needle$' "${skill}"
    assert_output "1"

    run grep --count 'argument-hint' "${skill}"
    assert_output "1"

    # The hint advertises the token that skips step zero's block. It is a UI
    # affordance and only shows on a slash invocation, so the body has to carry
    # the same token for the model-invoked path: if the two drift, the hint
    # promises a phrase the flow no longer honours.
    local token
    token=$(sed --quiet "s/^.*argument-hint:.*add '\\([^']*\\)'.*$/\\1/p" "${skill}")
    [ -n "${token}" ] || fail "argument-hint advertises no step zero bypass token"

    # The backticked form, not the bare words: the prose lists plain-language
    # equivalents such as the whole flow, and matching those would let the
    # advertised token drift while the test still passed.
    grep --quiet --fixed-strings -- "\`${token}\`" \
        "${BATS_TEST_DIRNAME}/../references/step-zero.md" ||
        fail "step-zero.md does not name \`${token}\` as the advertised token"

    local step_zero
    step_zero=$(sed --quiet '/^### 0\./,/^### 1\./p' "${skill}")
    [[ "${step_zero}" == *"\`${token}\`"* ]] ||
        fail "step 0 does not name \`${token}\` as the advertised token"

    # the description is a folded YAML scalar, so it is unwrapped to one line
    # before any phrase is looked for
    local description
    description=$(sed --quiet '/^description: >/,/^metadata:/p' "${skill}" |
        sed '1d;$d' | tr '\n' ' ' | tr --squeeze-repeats ' ')

    local phrase
    for phrase in "a file you wrote but cannot locate" \
        "the location is recalled rather than known" \
        "turns out not to exist" \
        "Grep and Glob are cheaper and better"; do
        [[ "${description}" == *"${phrase}"* ]] ||
            fail "the description lost a trigger phrase: ${phrase}"
    done

    # the predicate trigger, added in one clause rather than by rewriting
    [[ "${description}" == *"whether something was ever run, deployed or last touched"* ]] ||
        fail "the description names no predicate trigger"
}

@test "docs: the nine steps are all present, in order, each with a Done when" {
    local -r skill="${DOCS[0]}"

    local headings
    headings=$(grep --extended-regexp '^### [0-8]\. ' "${skill}")

    run grep --count '' <<<"${headings}"
    assert_output "9"

    local index
    for index in 0 1 2 3 4 5 6 7 8; do
        grep --quiet --extended-regexp "^### ${index}\\. " "${skill}" ||
            fail "step ${index} is missing"
    done

    # the headings appear in the order they are numbered, so a renumbering that
    # leaves a step in the wrong place is caught rather than merely counted
    local numbers
    numbers=$(grep --only-matching --extended-regexp '^### [0-8]\.' "${skill}" |
        grep --only-matching --extended-regexp '[0-8]')
    [ "${numbers}" = "$(printf '%s\n' 0 1 2 3 4 5 6 7 8)" ] ||
        fail "the steps are numbered out of order: ${numbers}"

    run grep --count '^\*\*Done when\*\*' "${skill}"
    assert_output "9"
}

@test "docs: the register rule and the three verdicts are stated in SKILL.md" {
    local -r skill="${DOCS[0]}"

    grep --quiet --fixed-strings 'never printed above the register that produced it' "${skill}" ||
        fail "SKILL.md does not state the register rule"

    local verdict
    for verdict in FOUND PROVEN "NOT PROVEN"; do
        grep --quiet --fixed-strings -- "${verdict}" "${skill}" ||
            fail "SKILL.md does not name the ${verdict} verdict"
    done

    grep --quiet --fixed-strings 'There is no fourth' "${skill}" ||
        fail "SKILL.md does not say there is no fourth verdict"
}
