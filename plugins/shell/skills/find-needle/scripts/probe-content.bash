#!/usr/bin/env bash

# Ranks files by how many of the needle keywords they contain, and only then by
# how often. One keyword hitting many times must never outrank a file that hits
# several distinct keywords: the needle is remembered as a combination of
# words, not as a word repeated.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="probe-content.bash"
readonly SURFACE_DEFAULT="filesystem"
readonly IGNORE_BASENAME=".needleignore"
readonly GLOBAL_IGNORE="${XDG_CONFIG_HOME:-${HOME}/.config}/find-needle/ignore"

readonly SCORE_PER_KEYWORD=100
readonly SCORE_PER_PATH_HIT=25
readonly OCCURRENCES_CAP=25
readonly SEPARATOR=$'\x1f'

# A location hint is worth less than one distinct needle, so a correct hunch
# can reorder files that matched equally well but can never invent a match the
# words did not support. That ceiling is what makes a wrong hint survivable:
# the needle stays in the table, lower down, rather than falling outside it the
# way --dir and --path would put it.
readonly SCORE_PER_NEAR_HIT=50

ROOT=""
SURFACE="${SURFACE_DEFAULT}"
ALL="false"
MIN_KEYWORDS=1
TOP=20
LINES_PER_FILE=2
NEEDLES=()
DIR_NAMES=()
PATHS=()
EXCLUDES=()
USE_DEFAULT_EXCLUDES="true"
EXTENSIONS=()
NEAR=()
IGNORE_FILES=()
USE_DEFAULT_IGNORES="true"
EXCLUDE_NESTED_REPOS="false"
NESTED_REPOS_EXCLUDED=0
NESTED_REPOS_FILE=""
NEWER_THAN=""
OLDER_THAN=""

DIR_GIVEN="false"
EXT_GIVEN="false"
ANY_EXT="false"

WORK_DIR=""

function cleanup() {
    if [ -n "${WORK_DIR}" ]; then
        rm -rf "${WORK_DIR}"
    fi
    fn_flush_records
    fn_close_records
}

function usage() {
    echo_stderr "${PROGRAM} - rank files by how many of your keywords they contain"
    echo_stderr ""
    echo_stderr "  --needle WORD          a word you remember in the file, repeatable"
    echo_stderr "  --root DIR             where to start, default ~"
    echo_stderr "  --dir NAME             include every directory with this name, default .local"
    echo_stderr "  --path DIR             include this directory verbatim, repeatable"
    echo_stderr "  --all                  search the whole root"
    echo_stderr "  --exclude GLOB         drop this path and its subtree, repeatable"
    echo_stderr "  --no-default-excludes  also walk the caches and vendored trees under the root"
    echo_stderr "  --ext EXT              file extension to read, default md, repeatable"
    echo_stderr "  --any-ext              read every file type; the widest the type axis goes,"
    echo_stderr "                         and required before a run can sweep a surface"
    echo_stderr "  --near DIR             rank files under DIR higher without excluding any"
    echo_stderr "                         other, repeatable"
    echo_stderr "  --ignore-file PATH     add a .gitignore-format ignore file, repeatable"
    echo_stderr "  --no-ignore-file       skip the default and discovered ignore files"
    echo_stderr "  --exclude-nested-repos drop every repository cloned below the root"
    echo_stderr "  --newer SPEC           only files changed within this duration or since this date"
    echo_stderr "  --older SPEC           only files changed before it"
    echo_stderr "  --min N                report only files matching at least N needles"
    echo_stderr "  --top N                report at most N files, 0 for all"
    echo_stderr "  --lines N              matched lines to print per file, 0 for none"
    echo_stderr "  --surface NAME         the surface being searched, only 'filesystem'"
    echo_stderr "  --format jsonl|text    records or the ranked table"
    echo_stderr "  --help                 this text"
    echo_stderr ""
    echo_stderr "  Score: ${SCORE_PER_KEYWORD} per distinct needle found, ${SCORE_PER_PATH_HIT} per needle found"
    echo_stderr "  in the path, plus occurrences capped at ${OCCURRENCES_CAP} per needle, so one word"
    echo_stderr "  repeated cannot outrank two words found once. Files tied on score share a"
    echo_stderr "  rank and are ordered by uncapped occurrences, then shallowest path first."
    echo_stderr ""
    echo_stderr "  --near adds ${SCORE_PER_NEAR_HIT}, once, to a file under one of the named directories."
    echo_stderr "  It is a hint, not a constraint: it reorders the table and never shrinks it,"
    echo_stderr "  so a wrong hint costs a noisier ranking rather than a missed needle. Use"
    echo_stderr "  --path or --dir when you want the haystack itself narrowed."
    echo_stderr ""
    echo_stderr "  Words given as positional arguments are needles too."
    echo_stderr "  ${PROGRAM} --min 2 --needle migration --needle rollback"
}

function parse_arguments() {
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
        --dir)
            DIR_NAMES+=("${2:-}")
            DIR_GIVEN="true"
            shift 2
            ;;
        --path)
            PATHS+=("${2:-}")
            DIR_GIVEN="true"
            shift 2
            ;;
        --all)
            ALL="true"
            DIR_GIVEN="true"
            shift
            ;;
        --exclude)
            EXCLUDES+=("${2:-}")
            shift 2
            ;;
        --no-default-excludes)
            USE_DEFAULT_EXCLUDES="false"
            shift
            ;;
        --ext)
            EXTENSIONS+=("${2:-}")
            EXT_GIVEN="true"
            shift 2
            ;;
        --near)
            NEAR+=("${2:-}")
            shift 2
            ;;
        --any-ext)
            ANY_EXT="true"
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
        --newer)
            NEWER_THAN="${2:-}"
            shift 2
            ;;
        --older)
            OLDER_THAN="${2:-}"
            shift 2
            ;;
        --min)
            MIN_KEYWORDS="${2:-}"
            shift 2
            ;;
        --top)
            TOP="${2:-}"
            shift 2
            ;;
        --lines)
            LINES_PER_FILE="${2:-}"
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
}

# fd exits 0 on a valid spec that matches nothing and 1 on a spec it cannot
# parse, so probing it is the cheapest way to tell a typo from an empty
# window. Without this, '--newer sixmonths' reports an empty haystack and
# reads as a finding rather than as the mistake it is.
function is_valid_time_spec() {
    local -r flag="${1}"
    local -r spec="${2}"

    fd --max-depth 1 "${flag}" "${spec}" . "${ROOT}" >/dev/null 2>&1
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
    for name in MIN_KEYWORDS TOP LINES_PER_FILE; do
        value="${!name}"
        if ! is_positive_integer "${value}"; then
            echo_stderr "${PROGRAM}: ${name} must be a non-negative integer, got: ${value}"
            return "${FN_EXIT_USAGE}"
        fi
    done

    if [ "${MIN_KEYWORDS}" -lt 1 ]; then
        MIN_KEYWORDS=1
    fi

    # Standalone the defaults are a convenience. Inside a hunt they would be an
    # unstated claim about where the needle is, and the whole point of the gate
    # is that such a claim is written down first.
    if [ "${ANY_EXT}" = "true" ] && [ "${EXT_GIVEN}" = "true" ]; then
        echo_stderr "${PROGRAM}: --any-ext and --ext are alternatives: one says every type, the other says which"
        return "${FN_EXIT_USAGE}"
    fi

    if fn_is_under_hunt; then
        local missing=()
        if [ "${EXT_GIVEN}" = "false" ] && [ "${ANY_EXT}" = "false" ]; then
            missing+=("--ext EXT or --any-ext")
        fi
        if [ "${DIR_GIVEN}" = "false" ]; then
            missing+=("one of --dir NAME, --path DIR or --all")
        fi
        if [ "${#missing[@]}" -gt 0 ]; then
            echo_stderr "${PROGRAM}: inside a hunt the haystack must be declared, not defaulted"
            local item
            for item in "${missing[@]}"; do
                echo_stderr "${PROGRAM}:   missing ${item}"
            done
            echo_stderr "${PROGRAM}: record the claim with hunt declare, and hunt run will pass it here"
            return "${FN_EXIT_USAGE}"
        fi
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

    if [ -n "${NEWER_THAN}" ] && ! is_valid_time_spec --changed-within "${NEWER_THAN}"; then
        echo_stderr "${PROGRAM}: --newer is not a valid date or duration: ${NEWER_THAN}"
        echo_stderr "${PROGRAM}: try a duration such as '6months', or a date such as '2026-03-01'"
        return "${FN_EXIT_USAGE}"
    fi

    if [ -n "${OLDER_THAN}" ] && ! is_valid_time_spec --changed-before "${OLDER_THAN}"; then
        echo_stderr "${PROGRAM}: --older is not a valid date or duration: ${OLDER_THAN}"
        echo_stderr "${PROGRAM}: try a duration such as '6months', or a date such as '2026-03-01'"
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${#DIR_NAMES[@]}" -eq 0 ] && [ "${#PATHS[@]}" -eq 0 ]; then
        DIR_NAMES=(".local")
    fi

    # Package caches, SDKs and application support trees hold nothing the user
    # wrote, so by default they are pruned rather than left to crowd the ranks.
    if [ "${USE_DEFAULT_EXCLUDES}" = "true" ]; then
        local cache
        for cache in .local Library .cache .ansible .android-sdk .bundle .cargo \
            .dotnet .npm .nuget .rustup .serena; do
            EXCLUDES+=("${HOME}/${cache}")
        done
    fi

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

    if [ "${USE_DEFAULT_IGNORES}" = "true" ] && is_readable_file "${GLOBAL_IGNORE}"; then
        IGNORE_FILES=("${GLOBAL_IGNORE}" "${IGNORE_FILES[@]}")
    fi

    # An empty extension list is the type axis at its widest, and is reachable
    # only by asking for it: the default stays md so the ordinary run is cheap.
    if [ "${#EXTENSIONS[@]}" -eq 0 ] && [ "${ANY_EXT}" = "false" ]; then
        EXTENSIONS=("md")
    fi

    # A hint that names nothing is dropped rather than fatal, because a hint is
    # never load-bearing. It is still said out loud: a silently inert --near
    # would read as a hunch that was tested and failed, when it was never
    # applied at all.
    local hint resolved_hint
    local resolved_hints=()
    for hint in ${NEAR[@]+"${NEAR[@]}"}; do
        if ! resolved_hint=$(cd "${hint}" 2>/dev/null && pwd -P); then
            echo_stderr "${PROGRAM}: --near names no readable directory, dropping it: ${hint}"
            continue
        fi
        resolved_hints+=("${resolved_hint}")
    done
    NEAR=(${resolved_hints[@]+"${resolved_hints[@]}"})
}

# A boolean, not a count: nested hints must not pay twice, and the question a
# hint answers is whether the file turned up where it was expected.
function is_near() {
    local -r candidate="${1}"
    local hint

    for hint in ${NEAR[@]+"${NEAR[@]}"}; do
        if [ "${candidate}" = "${hint}" ] || [[ "${candidate}" == "${hint}/"* ]]; then
            return 0
        fi
    done

    return 1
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

function append_filter_args() {
    local -n target="${1}"
    local ignore_file glob prune

    for ignore_file in "${IGNORE_FILES[@]}"; do
        target+=(--ignore-file "${ignore_file}")
    done

    # Prunes are applied to the directory walk as well as the file walk, so a
    # cache is never descended into by either.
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

# Prints the haystack directories, one per line.
function collect_directories() {
    local candidates=""
    local name path resolved

    if [ "${ALL}" = "true" ]; then
        candidates="${ROOT}"
    else
        local dir_args=(--hidden --no-ignore --type d --absolute-path)
        append_filter_args dir_args

        for name in "${DIR_NAMES[@]}"; do
            local found=""
            # Run from the root so a slash-anchored ignore pattern is relative
            # to it rather than to wherever the caller happened to be.
            if ! found=$(cd "${ROOT}" && fd "${dir_args[@]}" \
                --glob "${name}" . 2>/dev/null); then
                echo_stderr "${PROGRAM}: directory scan failed for name: ${name}"
                return 1
            fi
            candidates+="${found}"$'\n'
        done

        for path in "${PATHS[@]}"; do
            if ! resolved=$(cd "${path}" 2>/dev/null && pwd -P); then
                echo_stderr "${PROGRAM}: not a readable directory: ${path}"
                return 1
            fi
            candidates+="${resolved}"$'\n'
        done
    fi

    local dir
    while IFS= read -r dir; do
        [ -z "${dir}" ] && continue
        dir="${dir%/}"
        is_excluded "${dir}" && continue
        echo "${dir}"
    done <<<"${candidates}" | sort -u
}

# Writes the NUL-separated file list for the given directories to stdout.
function collect_files() {
    local -r directories_file="${1}"
    local fd_args=(--hidden --no-ignore --type f --absolute-path --print0)
    local ext dir

    for ext in ${EXTENSIONS[@]+"${EXTENSIONS[@]}"}; do
        fd_args+=(--extension "${ext}")
    done

    # Age is filtered during the walk fd is already doing, so a file outside
    # the window is never opened by the keyword pass at all.
    if [ -n "${NEWER_THAN}" ]; then
        fd_args+=(--changed-within "${NEWER_THAN}")
    fi

    if [ -n "${OLDER_THAN}" ]; then
        fd_args+=(--changed-before "${OLDER_THAN}")
    fi

    append_filter_args fd_args

    while IFS= read -r dir; do
        [ -z "${dir}" ] && continue
        # Each haystack is scanned from inside itself, so its own ignore file
        # anchors to it the way a .gitignore anchors to its own directory.
        local dir_args=("${fd_args[@]}")
        if [ "${USE_DEFAULT_IGNORES}" = "true" ] &&
            is_readable_file "${dir}/${IGNORE_BASENAME}"; then
            dir_args+=(--ignore-file "${IGNORE_BASENAME}")
        fi
        (cd "${dir}" && fd "${dir_args[@]}" . . 2>/dev/null) | without_nested_repos || true
    done <"${directories_file}"
}

# One "repo/" line per nested repository under the root, so a single
# fixed-string grep over the NUL-separated file list drops every file inside
# any of them, however the haystack directories were chosen.
function collect_nested_repos() {
    [ "${EXCLUDE_NESTED_REPOS}" = "true" ] || return 0

    NESTED_REPOS_FILE="${WORK_DIR}/nested-repos"
    fn_nested_repo_roots "${ROOT}" | sed 's#$#/#' >"${NESTED_REPOS_FILE}" || return 1
    NESTED_REPOS_EXCLUDED=$(grep --count . "${NESTED_REPOS_FILE}" || true)
}

function without_nested_repos() {
    if [ -z "${NESTED_REPOS_FILE}" ]; then
        cat
        return 0
    fi
    grep --null-data --invert-match --fixed-strings --file="${NESTED_REPOS_FILE}" || true
}

function score_files() {
    local -r files_file="${1}"
    local -A occurrences=()
    local -A keyword_hits=()
    local -A path_hits=()
    local -A raw_occurrences=()
    local -A seen=()
    local -A matched=()
    local keyword lowered file relative count line index

    for index in "${!NEEDLES[@]}"; do
        keyword="${NEEDLES[${index}]}"
        lowered="${keyword,,}"

        while IFS= read -r line; do
            [ -z "${line}" ] && continue
            # rg --count-matches emits "path:count", and a path may itself
            # contain a colon, so the count is taken from the right.
            count="${line##*:}"
            file="${line%:*}"
            if ! is_positive_integer "${count}"; then
                continue
            fi
            raw_occurrences["${file}"]=$((${raw_occurrences["${file}"]:-0} + count))
            if [ "${count}" -gt "${OCCURRENCES_CAP}" ]; then
                count="${OCCURRENCES_CAP}"
            fi
            occurrences["${file}"]=$((${occurrences["${file}"]:-0} + count))
            if [ -z "${matched["${file}${SEPARATOR}${index}"]+set}" ]; then
                matched["${file}${SEPARATOR}${index}"]=1
                keyword_hits["${file}"]=$((${keyword_hits["${file}"]:-0} + 1))
            fi
            seen["${file}"]=1
        done < <(xargs -0 rg --with-filename --count-matches --ignore-case \
            --fixed-strings --no-messages --regexp "${keyword}" \
            <"${files_file}" || true)

        while IFS= read -r -d '' file; do
            relative="${file#"${ROOT}"/}"
            if [[ "${relative,,}" == *"${lowered}"* ]]; then
                path_hits["${file}"]=$((${path_hits["${file}"]:-0} + 1))
                # A keyword recalled from the filename counts as found, so a
                # file named for the needle is not dropped by --min.
                if [ -z "${matched["${file}${SEPARATOR}${index}"]+set}" ]; then
                    matched["${file}${SEPARATOR}${index}"]=1
                    keyword_hits["${file}"]=$((${keyword_hits["${file}"]:-0} + 1))
                fi
                seen["${file}"]=1
            fi
        done <"${files_file}"
    done

    # The uncapped count and the depth are carried only to order files whose
    # capped scores are equal: the cap keeps repetition from beating
    # combination, and the tiebreak keeps the order inside a tie from being
    # alphabetical.
    # The hint is applied only to files the words already matched, so it can
    # reorder the table but never add a row to it.
    local score distinct relative depth near
    for file in "${!seen[@]}"; do
        distinct="${keyword_hits["${file}"]:-0}"
        near=0
        if is_near "${file}"; then
            near=1
        fi
        score=$((distinct * SCORE_PER_KEYWORD))
        score=$((score + ${path_hits["${file}"]:-0} * SCORE_PER_PATH_HIT))
        score=$((score + near * SCORE_PER_NEAR_HIT))
        score=$((score + ${occurrences["${file}"]:-0}))
        relative="${file#"${ROOT}"/}"
        depth="${relative//[^\/]/}"
        depth="${#depth}"
        printf '%d\t%d\t%d\t%d\t%d\t%d\t%d\t%s\n' "${score}" "${distinct}" \
            "${occurrences["${file}"]:-0}" "${path_hits["${file}"]:-0}" \
            "${raw_occurrences["${file}"]:-0}" "${depth}" "${near}" "${file}"
    done
}

function matched_lines_json() {
    local -r file="${1}"
    local rg_args=(--line-number --ignore-case --fixed-strings --no-messages
        --max-count "${LINES_PER_FILE}" --no-filename)
    local keyword

    if ((LINES_PER_FILE == 0)); then
        echo "[]"
        return 0
    fi

    for keyword in "${NEEDLES[@]}"; do
        rg_args+=(--regexp "${keyword}")
    done

    local lines=()
    local line
    while IFS= read -r line; do
        # Long lines in generated markdown make the table unreadable.
        if [ "${#line}" -gt 140 ]; then
            line="${line:0:137}..."
        fi
        lines+=("${line}")
    done < <(rg "${rg_args[@]}" -- "${file}" || true)

    if [ "${#lines[@]}" -eq 0 ]; then
        echo "[]"
        return 0
    fi

    printf '%s\n' "${lines[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

function emit_haystack() {
    local needles_json prunes_json excludes_json ignores_json extensions_json
    local near_json

    needles_json=$(array_to_json "${NEEDLES[@]}") || return 1
    prunes_json=$(array_to_json "${PRUNE_DIRS[@]}") || return 1
    excludes_json=$(array_to_json "${EXCLUDES[@]}") || return 1
    extensions_json=$(array_to_json ${EXTENSIONS[@]+"${EXTENSIONS[@]}"}) || return 1
    ignores_json=$(array_to_json "${IGNORE_FILES[@]}") || return 1
    near_json=$(array_to_json ${NEAR[@]+"${NEAR[@]}"}) || return 1

    fn_emit_haystack \
        "roots:=$(printf '%s' "${ROOT}" | jq --raw-input --compact-output '[.]')" \
        "prunes:=${prunes_json}" \
        "excludes:=${excludes_json}" \
        "ignore_files:=${ignores_json}" \
        "extensions:=${extensions_json}" \
        "needles:=${needles_json}" \
        "near:=${near_json}" \
        "location_unrestricted:=${ALL}" \
        "type_unrestricted:=${ANY_EXT}" \
        "exclude_nested_repos:=${EXCLUDE_NESTED_REPOS}" \
        "nested_repos_excluded:=${NESTED_REPOS_EXCLUDED}" \
        "newer_than=${NEWER_THAN}" \
        "older_than=${OLDER_THAN}" \
        "directories:=${DIRECTORY_COUNT}" \
        "files:=${FILE_COUNT}" \
        "matched:=${MATCHED_COUNT}" \
        "shown:=${SHOWN_COUNT}" \
        "entries_considered:=${FILE_COUNT}"
}

function array_to_json() {
    if [ "${#}" -eq 0 ]; then
        echo "[]"
        return 0
    fi
    printf '%s\n' "${@}" | jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

DIRECTORY_COUNT=0
FILE_COUNT=0
MATCHED_COUNT=0
SHOWN_COUNT=0

function run() {
    fn_set_identity "probe-content" "${SURFACE}"
    fn_set_text_renderer "render"

    fn_preflight fd rg sort xargs || return "${FN_EXIT_INTERNAL}"

    WORK_DIR=$(mktemp -d) || return "${FN_EXIT_INTERNAL}"
    fn_open_records || return "${FN_EXIT_INTERNAL}"

    local -r directories_file="${WORK_DIR}/directories"
    local -r files_file="${WORK_DIR}/files"
    local -r scores_file="${WORK_DIR}/scores"

    collect_directories >"${directories_file}" || return "${FN_EXIT_INTERNAL}"
    DIRECTORY_COUNT=$(grep --count . "${directories_file}" || true)

    if [ "${DIRECTORY_COUNT}" -eq 0 ]; then
        emit_haystack || return "${FN_EXIT_INTERNAL}"
        echo_stderr "${PROGRAM}: haystack is empty under ${ROOT}"
        return "${FN_EXIT_NOTHING}"
    fi

    collect_nested_repos || return "${FN_EXIT_INTERNAL}"
    collect_files "${directories_file}" >"${files_file}"
    FILE_COUNT=$(tr -dc '\0' <"${files_file}" | wc -c | tr -d ' ')

    if [ "${FILE_COUNT}" -eq 0 ]; then
        emit_haystack || return "${FN_EXIT_INTERNAL}"
        echo_stderr "${PROGRAM}: no ${EXTENSIONS[0]+.${EXTENSIONS[0]} }files in ${DIRECTORY_COUNT} haystack directories"
        return "${FN_EXIT_NOTHING}"
    fi

    echo_stderr "${PROGRAM}: searching ${FILE_COUNT} file(s) in ${DIRECTORY_COUNT} directories for: ${NEEDLES[*]}"

    # Score descending, then uncapped occurrences descending, then depth
    # ascending, then path, under whatever collation the caller's locale gives.
    score_files "${files_file}" |
        sort --field-separator=$'\t' --key=1,1nr --key=5,5nr --key=6,6n --key=8,8 >"${scores_file}"

    local scores=() distincts=() occurrences_list=() path_hits_list=() near_list=() files=()
    local score distinct occurrences path_hits near file
    while IFS=$'\t' read -r score distinct occurrences path_hits _ _ near file; do
        [ -z "${file}" ] && continue
        ((distinct < MIN_KEYWORDS)) && continue
        scores+=("${score}")
        distincts+=("${distinct}")
        occurrences_list+=("${occurrences}")
        path_hits_list+=("${path_hits}")
        near_list+=("${near}")
        files+=("${file}")
    done <"${scores_file}"

    MATCHED_COUNT="${#files[@]}"
    SHOWN_COUNT="${MATCHED_COUNT}"
    if ((TOP > 0 && SHOWN_COUNT > TOP)); then
        SHOWN_COUNT="${TOP}"
    fi

    emit_haystack || return "${FN_EXIT_INTERNAL}"

    if [ "${MATCHED_COUNT}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: no file matched at least ${MIN_KEYWORDS} of: ${NEEDLES[*]}"
        return "${FN_EXIT_NOTHING}"
    fi

    # Competition ranking: files with one score share the rank of the first of
    # them, and the next distinct score takes the rank of its position, so a
    # repeated rank is visible in the table as the tie it is.
    local position rank=0 tied lines_json tied_at_top=0
    for ((position = 0; position < SHOWN_COUNT; position++)); do
        if ((position == 0)) || [ "${scores[position]}" != "${scores[position - 1]}" ]; then
            rank=$((position + 1))
        fi
        tied="false"
        if ((position > 0)) && [ "${scores[position]}" = "${scores[position - 1]}" ]; then
            tied="true"
        elif ((position + 1 < MATCHED_COUNT)) && [ "${scores[position]}" = "${scores[position + 1]}" ]; then
            tied="true"
        fi
        if ((rank == 1)) && [ "${tied}" = "true" ]; then
            tied_at_top=$((tied_at_top + 1))
        fi

        lines_json=$(matched_lines_json "${files[position]}") || return "${FN_EXIT_INTERNAL}"
        fn_emit_record hit \
            "path=${files[position]}" \
            "score:=${scores[position]}" \
            "distinct:=${distincts[position]}" \
            "of:=${#NEEDLES[@]}" \
            "occurrences:=${occurrences_list[position]}" \
            "path_hits:=${path_hits_list[position]}" \
            "near:=${near_list[position]}" \
            "rank:=${rank}" \
            "tied:=${tied}" \
            "lines:=${lines_json}" || return "${FN_EXIT_INTERNAL}"
    done

    if ((tied_at_top > 1)); then
        echo_stderr "${PROGRAM}: ${tied_at_top} file(s) tied at the top score ${scores[0]}; the order among them is by occurrences, then depth"
    fi
    if ((SHOWN_COUNT < MATCHED_COUNT)); then
        echo_stderr "${PROGRAM}: reported ${SHOWN_COUNT} of ${MATCHED_COUNT} matching file(s); --top 0 for all"
    else
        echo_stderr "${PROGRAM}: reported ${SHOWN_COUNT} file(s)"
    fi
    return "${FN_EXIT_HITS}"
}

trap cleanup EXIT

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
