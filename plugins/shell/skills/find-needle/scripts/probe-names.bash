#!/usr/bin/env bash

# Ranks directory and file names against the needle keywords. Reads no file
# contents, and walks the whole root regardless of any narrowing, because a
# needle remembered by name is often not where it was said to be.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-names.bash"
readonly SURFACE_DEFAULT="filesystem"
readonly IGNORE_BASENAME=".needleignore"
readonly GLOBAL_IGNORE="${XDG_CONFIG_HOME:-${HOME}/.config}/find-needle/ignore"

ROOT=""
SURFACE="${SURFACE_DEFAULT}"
MIN_KEYWORDS=1
TOP=20
NEEDLES=()
EXCLUDES=()
USE_DEFAULT_EXCLUDES="true"
IGNORE_FILES=()
USE_DEFAULT_IGNORES="true"
EXCLUDE_NESTED_REPOS="false"
NESTED_REPOS_EXCLUDED=0
NESTED_REPOS_FILE=""

function usage() {
    echo_stderr "${PROGRAM} - rank directory and file names against what you remember"
    echo_stderr ""
    echo_stderr "  --needle WORD          a word you remember in the name, repeatable"
    echo_stderr "  --root DIR             where to start the walk, default ~"
    echo_stderr "  --exclude GLOB         drop this path and its subtree, repeatable"
    echo_stderr "  --no-default-excludes  also walk the caches and vendored trees under the root"
    echo_stderr "  --ignore-file PATH     add a .gitignore-format ignore file, repeatable"
    echo_stderr "  --no-ignore-file       skip the default and discovered ignore files"
    echo_stderr "  --exclude-nested-repos drop every repository cloned below the root"
    echo_stderr "  --min N                report only entries named for at least N needles"
    echo_stderr "  --top N                report at most N entries, 0 for all"
    echo_stderr "  --surface NAME         the surface being searched, only 'filesystem'"
    echo_stderr "  --format jsonl|text    records or the ranked table"
    echo_stderr "  --dir NAME             accepted and ignored: this probe walks the whole root"
    echo_stderr "  --path DIR             accepted and ignored: this probe walks the whole root"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  Words given as positional arguments are needles too."
    echo_stderr "  ${PROGRAM} --root ~ --needle agent-introspection"
}

function parse_arguments() {
    local narrowing_given="false"

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --needle)
            NEEDLES+=("${2:-}")
            shift 2
            ;;
        --root)
            ROOT="${2:-}"
            shift 2
            ;;
        --exclude)
            EXCLUDES+=("${2:-}")
            shift 2
            ;;
        --no-default-excludes)
            USE_DEFAULT_EXCLUDES="false"
            shift
            ;;
        --ignore-file)
            IGNORE_FILES+=("${2:-}")
            shift 2
            ;;
        --no-ignore-file)
            USE_DEFAULT_IGNORES="false"
            shift
            ;;
        --exclude-nested-repos)
            EXCLUDE_NESTED_REPOS="true"
            shift
            ;;
        --min)
            MIN_KEYWORDS="${2:-}"
            shift 2
            ;;
        --top)
            TOP="${2:-}"
            shift 2
            ;;
        --surface)
            SURFACE="${2:-}"
            shift 2
            ;;
        --format)
            fn_set_format "${2:-}" || return "${FN_EXIT_USAGE}"
            shift 2
            ;;
        --dir | --path)
            narrowing_given="true"
            shift 2
            ;;
        --help)
            usage
            return 100
            ;;
        --*)
            echo_stderr "${PROGRAM}: unknown option '${1}'"
            usage
            return "${FN_EXIT_USAGE}"
            ;;
        *)
            NEEDLES+=("${1}")
            shift
            ;;
        esac
    done

    # The narrowing filters are the constraint under suspicion, so this probe
    # discards them and says so rather than pretending it honoured them.
    if [ "${narrowing_given}" = "true" ]; then
        echo_stderr "${PROGRAM}: walks the whole root; ignoring --dir and --path"
    fi
}

function validate_arguments() {
    if [ "${#NEEDLES[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no needles given"
        usage
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${SURFACE}" != "${SURFACE_DEFAULT}" ]; then
        echo_stderr "${PROGRAM}: --surface must be ${SURFACE_DEFAULT}, got '${SURFACE}'"
        return "${FN_EXIT_USAGE}"
    fi

    local name value
    for name in MIN_KEYWORDS TOP; do
        value="${!name}"
        if ! is_positive_integer "${value}"; then
            echo_stderr "${PROGRAM}: ${name} must be a non-negative integer, got: ${value}"
            return "${FN_EXIT_USAGE}"
        fi
    done

    if [ "${MIN_KEYWORDS}" -lt 1 ]; then
        MIN_KEYWORDS=1
    fi

    if [ -z "${ROOT}" ]; then
        ROOT="${HOME}"
    fi

    local resolved
    if ! resolved=$(cd "${ROOT}" 2>/dev/null && pwd -P); then
        echo_stderr "${PROGRAM}: root is not a readable directory: ${ROOT}"
        return "${FN_EXIT_USAGE}"
    fi
    ROOT="${resolved}"

    # Package caches, SDKs and application support trees hold nothing the user
    # wrote, so by default they are pruned rather than left to crowd the ranks.
    if [ "${USE_DEFAULT_EXCLUDES}" = "true" ]; then
        local cache
        for cache in .local Library .cache .ansible .android-sdk .bundle .cargo \
            .dotnet .npm .nuget .rustup .serena; do
            EXCLUDES+=("${HOME}/${cache}")
        done
    fi

    # fd runs from a directory of its own choosing, so a relative ignore path
    # given on the command line has to be pinned down first.
    local ignore_file resolved_ignore
    local resolved_ignores=()
    for ignore_file in "${IGNORE_FILES[@]}"; do
        if ! is_readable_file "${ignore_file}"; then
            echo_stderr "${PROGRAM}: ignore file is not readable: ${ignore_file}"
            return "${FN_EXIT_USAGE}"
        fi
        resolved_ignore="$(cd "$(dirname "${ignore_file}")" && pwd -P)/$(basename "${ignore_file}")"
        resolved_ignores+=("${resolved_ignore}")
    done
    IGNORE_FILES=("${resolved_ignores[@]}")

    # An explicit --ignore-file must exist; a global default that was never
    # created is the normal case and says nothing. It goes first so the
    # explicit ones outrank it.
    if [ "${USE_DEFAULT_IGNORES}" = "true" ] && is_readable_file "${GLOBAL_IGNORE}"; then
        IGNORE_FILES=("${GLOBAL_IGNORE}" "${IGNORE_FILES[@]}")
    fi
}

function is_excluded() {
    local -r candidate="${1}"
    local glob

    for glob in "${EXCLUDES[@]}"; do
        # Excluding a directory excludes its subtree, which is the only reading
        # that makes `--exclude ~/.local` mean what it looks like it means.
        # shellcheck disable=SC2053
        if [[ "${candidate}" == ${glob} ]] || [[ "${candidate}" == ${glob}/* ]]; then
            return 0
        fi
    done

    return 1
}

# Patterns from a discovered .needleignore are anchored to the directory that
# file sits in, which fd's --ignore-file cannot express, so the filter is
# applied here next to the absolute-glob exclusion.
NEEDLEIGNORE_RULES=()

function collect_needleignore_rules() {
    [ "${USE_DEFAULT_IGNORES}" = "true" ] || return 0

    local file directory pattern
    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        directory="$(dirname "${file}")"
        while IFS= read -r pattern; do
            pattern="${pattern%%#*}"
            pattern="${pattern#"${pattern%%[![:space:]]*}"}"
            pattern="${pattern%"${pattern##*[![:space:]]}"}"
            [ -n "${pattern}" ] || continue
            NEEDLEIGNORE_RULES+=("${directory}${SEPARATOR}${pattern%/}")
        done <"${file}"
    done < <(fd --hidden --no-ignore --absolute-path --type f \
        --glob "${IGNORE_BASENAME}" "${ROOT}" 2>/dev/null || true)
}

function is_needleignored() {
    local -r candidate="${1}"
    local rule directory pattern relative

    for rule in "${NEEDLEIGNORE_RULES[@]}"; do
        directory="${rule%%"${SEPARATOR}"*}"
        pattern="${rule#*"${SEPARATOR}"}"

        [[ "${candidate}" == "${directory}"/* ]] || continue
        relative="${candidate#"${directory}/"}"

        # A pattern with a slash is anchored to the ignore file's directory; a
        # bare name matches at any depth, which is the .gitignore rule.
        if [[ "${pattern}" == */* ]]; then
            # shellcheck disable=SC2053
            if [[ "${relative}" == ${pattern} ]] || [[ "${relative}" == ${pattern}/* ]]; then
                return 0
            fi
        else
            # shellcheck disable=SC2053
            if [[ "${relative}" == ${pattern} ]] || [[ "${relative}" == ${pattern}/* ]] ||
                [[ "${relative}" == */${pattern} ]] || [[ "${relative}" == */${pattern}/* ]]; then
                return 0
            fi
        fi
    done

    return 1
}

readonly SEPARATOR=$'\x1f'

function fd_arguments() {
    local -n target="${1}"
    local ignore_file prune glob

    for ignore_file in "${IGNORE_FILES[@]}"; do
        target+=(--ignore-file "${ignore_file}")
    done

    # Prunes keep a name search usable over a whole home directory: every hit
    # inside a dependency tree or a cache is a copy of something a project also
    # holds, so it can only ever be a duplicate of the needle.
    for prune in "${PRUNE_DIRS[@]}"; do
        target+=(--exclude "${prune}")
    done

    for glob in "${EXCLUDES[@]}"; do
        # fd matches --exclude against the path it is walking, which is
        # relative to the directory it was started in. An absolute glob can
        # never match one, so it stays a haystack-pruning rule only, applied
        # by is_excluded.
        if [ "${glob:0:1}" = "/" ]; then
            continue
        fi
        target+=(--exclude "${glob}")
    done
}

ENTRIES_CONSIDERED=0

# Writes one "repo/" line per nested repository, so a single fixed-string grep
# drops every entry under any of them; each entry is given a trailing slash
# for the comparison so the repository's own directory is dropped as well.
function collect_nested_repos() {
    [ "${EXCLUDE_NESTED_REPOS}" = "true" ] || return 0

    NESTED_REPOS_FILE="$(dirname "${FN_RECORDS_FILE}")/nested-repos"
    fn_nested_repo_roots "${ROOT}" | sed 's#$#/#' >"${NESTED_REPOS_FILE}" || return 1
    NESTED_REPOS_EXCLUDED=$(grep --count . "${NESTED_REPOS_FILE}" || true)
}

function without_nested_repos() {
    if [ -z "${NESTED_REPOS_FILE}" ]; then
        cat
        return 0
    fi
    sed 's#/*$#/#' | grep --invert-match --fixed-strings --file="${NESTED_REPOS_FILE}" | sed 's#/$##' || true
}

# Prints hits, distinct-needle count first, then depth, then the path, so that
# a plain numeric sort ranks them. Depth breaks ties so a directory outranks
# the files nested inside it, which is the order a name-shaped needle is
# usually found in.
function rank_names() {
    local -A name_hits=()
    local -A matched=()
    local -A considered=()
    local fd_args=(--hidden --no-ignore --absolute-path --ignore-case
        --fixed-strings)
    fd_arguments fd_args

    local needle entry index depth
    for index in "${!NEEDLES[@]}"; do
        needle="${NEEDLES[${index}]}"
        while IFS= read -r entry; do
            [ -z "${entry}" ] && continue
            entry="${entry%/}"
            # fd hands back only the entries named for the needle, so what the
            # probe considered is each distinct one of those, once
            if [ -z "${considered["${entry}"]+set}" ]; then
                considered["${entry}"]=1
                ENTRIES_CONSIDERED=$((ENTRIES_CONSIDERED + 1))
            fi
            is_excluded "${entry}" && continue
            is_needleignored "${entry}" && continue
            if [ -z "${matched["${entry}${SEPARATOR}${index}"]+set}" ]; then
                matched["${entry}${SEPARATOR}${index}"]=1
                name_hits["${entry}"]=$((${name_hits["${entry}"]:-0} + 1))
            fi
        done < <(fd "${fd_args[@]}" "${needle}" "${ROOT}" 2>/dev/null | without_nested_repos || true)
    done

    for entry in "${!name_hits[@]}"; do
        depth="${entry//[!\/]/}"
        printf '%d\t%d\t%s\n' "${name_hits["${entry}"]}" "${#depth}" "${entry}"
    done | sort --field-separator=$'\t' --key=1,1nr --key=2,2n --key=3,3
}

function emit_haystack() {
    local needles_json prunes_json excludes_json ignores_json

    needles_json=$(printf '%s\n' "${NEEDLES[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1
    prunes_json=$(printf '%s\n' "${PRUNE_DIRS[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1
    excludes_json=$(printf '%s\n' "${EXCLUDES[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1
    ignores_json="[]"
    if [ "${#IGNORE_FILES[@]}" -gt 0 ]; then
        ignores_json=$(printf '%s\n' "${IGNORE_FILES[@]}" |
            jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1
    fi

    fn_emit_haystack \
        "roots:=$(printf '%s' "${ROOT}" | jq --raw-input --compact-output '[.]')" \
        "prunes:=${prunes_json}" \
        "excludes:=${excludes_json}" \
        "ignore_files:=${ignores_json}" \
        "needles:=${needles_json}" \
        "exclude_nested_repos:=${EXCLUDE_NESTED_REPOS}" \
        "nested_repos_excluded:=${NESTED_REPOS_EXCLUDED}" \
        "matched:=${MATCHED_COUNT}" \
        "shown:=${SHOWN_COUNT}" \
        "entries_considered:=${ENTRIES_CONSIDERED}"
}

# Where the matches live, by top-level directory under the root. With one
# needle every row scores the same and this is the only ranking information
# the run has; with a cut table it is what shows the haystack behind the cut.
function emit_distribution() {
    local -r ranked_file="${1}"
    local hits depth entry relative distribution

    distribution=$(while IFS=$'\t' read -r hits depth entry; do
        [ -z "${entry}" ] && continue
        ((hits < MIN_KEYWORDS)) && continue
        relative="${entry#"${ROOT}"/}"
        printf '%s\n' "${relative%%/*}"
    done <"${ranked_file}" |
        jq --raw-input --null-input --compact-output \
            --from-file "${SCRIPT_DIR}/jq/distribution.jq") || return 1

    fn_emit_record orienteering \
        "root=${ROOT}" \
        "matched:=${MATCHED_COUNT}" \
        "by_top_level:=${distribution}"
}

MATCHED_COUNT=0
SHOWN_COUNT=0

function run() {
    fn_set_identity "probe-names" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight fd rg sort || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    collect_needleignore_rules
    collect_nested_repos || return "${FN_EXIT_INTERNAL}"

    # Redirection rather than a command substitution: rank_names counts what
    # it walked, and a subshell would throw the count away.
    local ranked_file
    ranked_file="$(dirname "${FN_RECORDS_FILE}")/ranked"
    rank_names >"${ranked_file}" || return "${FN_EXIT_INTERNAL}"

    local hits depth entry kind
    while IFS=$'\t' read -r hits depth entry; do
        [ -z "${entry}" ] && continue
        ((hits < MIN_KEYWORDS)) && continue
        MATCHED_COUNT=$((MATCHED_COUNT + 1))
    done <"${ranked_file}"
    SHOWN_COUNT="${MATCHED_COUNT}"
    if ((TOP > 0 && SHOWN_COUNT > TOP)); then
        SHOWN_COUNT="${TOP}"
    fi

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${MATCHED_COUNT}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no directory or file is named for at least ${MIN_KEYWORDS} of: ${NEEDLES[*]}"
        return "${FN_EXIT_NOTHING}"
    fi

    local rank=0
    while IFS=$'\t' read -r hits depth entry; do
        [ -z "${entry}" ] && continue
        ((hits < MIN_KEYWORDS)) && continue
        ((rank >= SHOWN_COUNT)) && break

        rank=$((rank + 1))
        if [ -d "${entry}" ]; then
            kind="dir"
        else
            kind="file"
        fi

        fn_emit_record hit \
            "path=${entry}" \
            "kind=${kind}" \
            "distinct:=${hits}" \
            "of:=${#NEEDLES[@]}" \
            "depth:=${depth}" \
            "rank:=${rank}" || return "${FN_EXIT_INTERNAL}"
    done <"${ranked_file}"

    emit_distribution "${ranked_file}" || return "${FN_EXIT_INTERNAL}"

    if ((SHOWN_COUNT < MATCHED_COUNT)); then
        echo_stderr "${PROGRAM}: reported ${SHOWN_COUNT} of ${MATCHED_COUNT} name match(es); --top 0 for all"
    else
        echo_stderr "${PROGRAM}: reported ${SHOWN_COUNT} name match(es)"
    fi
    return "${FN_EXIT_HITS}"
}

trap 'fn_flush_records; fn_close_records' EXIT

status=0
parse_arguments "${@}" || status="${?}"
if [ "${status}" -ne 0 ]; then
    if [ "${status}" -eq 100 ]; then
        exit 0
    fi
    exit "${status}"
fi

validate_arguments || exit "${?}"
run || exit "${?}"
