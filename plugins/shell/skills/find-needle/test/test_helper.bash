#!/usr/bin/env bash

# shellcheck disable=SC2329
function probe() {
    local -r name="${1}"
    shift
    "${FIND_NEEDLE_TEST_DIR}/../scripts/${name}.bash" "${@}"
}

# shellcheck disable=SC2329
function contract_probe() {
    "${FIXTURES}/probe-contract.bash" "${@}"
}

function find_needle_test_setup() {
    FIND_NEEDLE_TEST_DIR="${BATS_TEST_DIRNAME}"
    SKILL_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    FIXTURES="${BATS_TEST_DIRNAME}/fixtures"
    export FIND_NEEDLE_TEST_DIR SKILL_ROOT FIXTURES
    # the builder reads them, and a test that re-enters bash gets a fresh shell
    export FIXTURE_SLUG FIXTURE_SESSION

    # tests assert against the shipped prune list rather than a copy of it
    # shellcheck source=../scripts/lib.bash
    source "${BATS_TEST_DIRNAME}/../scripts/lib.bash"
    export -f probe contract_probe build_haystack build_haystack_history \
        build_haystack_transcripts build_haystack_repo build_haystack_ages \
        fixture_stamp fixture_stat_field fixture_mtime

    # every probe reads it to choose its default output format, so a stray
    # value in the developer's environment would change what the tests see
    unset FIND_NEEDLE_HUNT
}

# The fixture. Every probe and hunt suite from phase 1 onward plants this tree
# in setup, so one defect here fails every suite at once.

readonly FIXTURE_SLUG="-w-projects-alpha"
readonly FIXTURE_SESSION="11111111-2222-3333-4444-555555555555"

# BSD touch and GNU touch agree on -t; only the epoch-to-stamp conversion
# differs, so that is the one thing worth detecting.
function fixture_stamp() {
    local -r epoch="${1}"

    if date -u -d "@${epoch}" +%Y%m%d%H%M 2>/dev/null; then
        return 0
    fi
    if date -u -r "${epoch}" +%Y%m%d%H%M 2>/dev/null; then
        return 0
    fi

    echo "cannot format an epoch with this date" >&2
    return 1
}

# Test-side only. probe-stat (200m-4a8x) owns the shipped dialect detection;
# the fixture tests need the same two fields to prove what they planted.
function fixture_stat_field() {
    local -r path="${1}"
    local -r field="${2}"
    local gnu_format bsd_format

    case "${field}" in
    inode)
        gnu_format="%i"
        bsd_format="%i"
        ;;
    nlink)
        gnu_format="%h"
        bsd_format="%l"
        ;;
    *)
        echo "unknown stat field: ${field}" >&2
        return 1
        ;;
    esac

    if stat --format="${gnu_format}" "${path}" 2>/dev/null; then
        return 0
    fi
    stat -f "${bsd_format}" "${path}"
}

function fixture_mtime() {
    local -r path="${1}"

    if stat --format=%Y "${path}" 2>/dev/null; then
        return 0
    fi
    stat -f %m "${path}"
}

function build_haystack() {
    local -r root="${1}"

    if [ -e "${root}" ]; then
        echo "build_haystack: ${root} already exists; the fixture is built once per test" >&2
        return 1
    fi

    mkdir -p "${root}" || return 1

    # The two planted needles. Three distinct keywords each, because ranking by
    # distinct keywords rather than by occurrences is the property 200m-wkis
    # has to prove.
    mkdir -p "${root}/notes/agent-introspection"
    cat >"${root}/notes/agent-introspection/SKILL.md" <<'NEEDLE'
# Agent introspection

Notes on introspection as a practice: what an agent can testify to about its
own run. The chaosphere sits behind it as an oracle, and orienteering is how
the surfaces are read before they are trusted.
NEEDLE

    mkdir -p "${root}/projects/alpha/.local/plans"
    cat >"${root}/projects/alpha/.local/plans/migration-rollback.md" <<'NEEDLE'
# Migration rollback

The migration runs forward in one pass. A rollback is a second migration, not
an undo, and the cutover is the only moment where both shapes are live.
NEEDLE

    # A needle in another extension, so --ext can be shown to widen the pass
    # rather than merely to run (200m-wkis).
    cat >"${root}/projects/alpha/.local/plans/migration-notes.txt" <<'NEEDLE'
Migration notes, kept as plain text.

The cutover window is the only part worth rehearsing.
NEEDLE

    # A decoy: one keyword many times, so a file with many occurrences of one
    # word must not outrank a file with several distinct words (200m-wkis).
    mkdir -p "${root}/decoys"
    {
        echo "# Repeated"
        local i
        for ((i = 0; i < 30; i++)); do
            echo "migration migration migration"
        done
    } >"${root}/decoys/repeated-keyword.md"

    # Every noise directory from PRUNE_DIRS holds a copy of a needle, so a
    # probe that forgets to prune reports duplicates (200m-u4qw, 200m-wkis).
    local noise
    for noise in "node_modules/copied" ".git/copied" ".venv/copied" \
        "Library/Caches/copied" "Code/User/History/abc123" \
        "vendor/copied" ".terraform/copied"; do
        mkdir -p "${root}/${noise}"
        cp "${root}/notes/agent-introspection/SKILL.md" "${root}/${noise}/SKILL.md"
    done

    # The field-test shape: one artifact reachable by two paths, and the
    # __pycache__ entry beside the working copy that proves it was imported
    # (200m-4a8x, 200m-kkjx, 200m-r2pe).
    mkdir -p "${root}/wip" "${root}/notes/modal/.assets" "${root}/wip/__pycache__"
    cat >"${root}/wip/app.py" <<'APP'
import modal

app = modal.App("uncensored-models")


@app.function()
def generate(prompt: str) -> str:
    return prompt
APP
    ln "${root}/wip/app.py" "${root}/notes/modal/.assets/app.py"
    printf 'not really bytecode\n' >"${root}/wip/__pycache__/app.cpython-313.pyc"

    # A symlink that resolves and one that does not, because a probe that
    # follows links blindly reports the same needle twice and then crashes on
    # the second (200m-4a8x).
    mkdir -p "${root}/links"
    # -s rather than --symbolic: BSD ln has no long flags and the fixture must
    # build on a machine that has only BSD tools
    ln -s "../notes/agent-introspection/SKILL.md" "${root}/links/to-needle.md"
    ln -s "./nowhere.md" "${root}/links/dangling.md"

    # A local ignore file, so 200m-wkis can prove the ignore is honoured.
    printf 'refs/\n' >"${root}/projects/alpha/.local/.needleignore"
    mkdir -p "${root}/projects/alpha/.local/refs"
    cp "${root}/projects/alpha/.local/plans/migration-rollback.md" \
        "${root}/projects/alpha/.local/refs/ignored-note.md"

    build_haystack_history "${root}" || return 1
    build_haystack_transcripts "${root}" || return 1
    build_haystack_repo "${root}" || return 1
    build_haystack_ages "${root}" || return 1
}

# The real zsh history switches from bare lines to extended format partway
# through and carries thousands of backslash continuations. A probe that reads
# only one of the two halves silently loses the older one (200m-ebba).
function build_haystack_history() {
    local -r root="${1}"
    mkdir -p "${root}/history"

    local file="${root}/history/zsh_history"
    local i
    {
        for ((i = 0; i < 197; i++)); do
            echo "ls -la /w/project-${i}"
        done
        echo "grep --recursive migration \\"
        echo "    projects/alpha"
        echo "python -c 'print(1)' \\"
        echo "    --flag \\"
        echo "    --other"
        echo "cat <<'IN' \\"
        echo "    heredocish"

        local epoch=1756000000
        for ((i = 0; i < 197; i++)); do
            echo ": $((epoch + i * 60)):0;ls -la /w/later-${i}"
        done
        echo ": $((epoch + 20000)):0;modal run wip/app.py"
        echo ": $((epoch + 20100)):0;rg --files-with-matches rollback \\"
        echo "    projects/alpha"
        echo ": $((epoch + 20200)):0;fd --extension py app \\"
        echo "    wip"
        echo ": $((epoch + 20300)):0;jq --raw-output '.type' \\"
        echo "    records.jsonl"
    } >"${file}"

    # Bash history has no timestamps unless HISTTIMEFORMAT was set, and the
    # difference decides whether an event can carry a date at all (200m-ebba).
    printf 'cd /w/projects/alpha\nmodal deploy wip/app.py\nls\n' \
        >"${root}/history/bash_history_bare"
    printf '#1756000000\ncd /w/projects/alpha\n#1756000060\nmodal deploy wip/app.py\n' \
        >"${root}/history/bash_history_timestamped"
}

# Claude Code writes one file per session plus a subagents directory beside it;
# a probe that globs only the top level misses every subagent (200m-m917).
function build_haystack_transcripts() {
    local -r root="${1}"
    local -r store="${root}/transcripts/${FIXTURE_SLUG}"

    mkdir -p "${store}/${FIXTURE_SESSION}/subagents" "${store}/memory"

    {
        printf '%s\n' "$(jq --null-input --compact-output \
            --arg session "${FIXTURE_SESSION}" \
            --arg cwd "${root}/projects/alpha" \
            '{type: "user", sessionId: $session, cwd: $cwd, timestamp: "2026-09-01T09:00:00Z", message: {role: "user", content: "where is the modal app"}}')"
        printf '%s\n' "$(jq --null-input --compact-output \
            --arg session "${FIXTURE_SESSION}" \
            --arg cwd "${root}/projects/alpha" \
            --arg command "modal run wip/app.py" \
            '{type: "assistant", sessionId: $session, cwd: $cwd, timestamp: "2026-09-01T09:00:05Z", message: {role: "assistant", content: [{type: "tool_use", name: "Bash", input: {command: $command, description: "run the modal app"}}]}}')"
    } >"${store}/${FIXTURE_SESSION}.jsonl"

    printf '%s\n' "$(jq --null-input --compact-output \
        --arg session "${FIXTURE_SESSION}" \
        --arg path "${root}/notes/agent-introspection/SKILL.md" \
        '{type: "assistant", sessionId: $session, timestamp: "2026-09-01T09:10:00Z", message: {role: "assistant", content: [{type: "tool_use", name: "Write", input: {file_path: $path, content: "# Agent introspection"}}]}}')" \
        >"${store}/${FIXTURE_SESSION}/subagents/agent-x.jsonl"

    printf '# Memory\n\n- the modal app lives under wip\n' >"${store}/memory/MEMORY.md"

    jq --null-input \
        --arg session "${FIXTURE_SESSION}" \
        --arg slug "${FIXTURE_SLUG}" \
        '{sessions: [{id: $session, project: $slug, lastActive: "2026-09-01T09:10:00Z"}]}' \
        >"${root}/transcripts/sessions-index.json"
}

# Four shapes git can testify to and the filesystem cannot: a live file, a file
# deleted in a later commit, a file that only ever existed on a branch nobody
# merged, and a stash (200m-jaeq).
function build_haystack_repo() {
    local -r repo="${1}/repo"
    mkdir -p "${repo}"

    git -C "${repo}" init --quiet --initial-branch=main
    git -C "${repo}" config user.email "fixture@example.invalid"
    git -C "${repo}" config user.name "Fixture"
    git -C "${repo}" config commit.gpgsign false

    printf '# Kept\n\nmigration notes\n' >"${repo}/kept.md"
    printf '# Removed\n\nrollback notes\n' >"${repo}/removed-later.md"
    git -C "${repo}" add kept.md removed-later.md
    git -C "${repo}" commit --quiet --message "add both notes"

    git -C "${repo}" rm --quiet removed-later.md
    git -C "${repo}" commit --quiet --message "remove the second note"

    git -C "${repo}" checkout --quiet -b abandoned
    printf '# Abandoned\n\ncutover sketch\n' >"${repo}/only-on-branch.md"
    git -C "${repo}" add only-on-branch.md
    git -C "${repo}" commit --quiet --message "sketch the cutover"
    git -C "${repo}" checkout --quiet main

    printf '# Kept\n\nmigration notes, edited but never committed\n' >"${repo}/kept.md"
    git -C "${repo}" stash push --quiet --message "an uncommitted edit"
}

# One needle recent and one old, so a time-bounded pass can be shown to
# exclude the right file rather than none (200m-wkis).
function build_haystack_ages() {
    local -r root="${1}"
    local epoch stamp

    epoch=$(date -u +%s) || return 1
    stamp=$(fixture_stamp $((epoch - 400 * 86400))) || return 1

    touch "${root}/notes/agent-introspection/SKILL.md" || return 1
    touch -t "${stamp}" "${root}/projects/alpha/.local/plans/migration-rollback.md" || return 1
}
