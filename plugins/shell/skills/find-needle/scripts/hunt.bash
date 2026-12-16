#!/usr/bin/env bash

# The orchestrator. Probes are recorded only when they are run through here,
# and this is the only script that will ever emit a verdict.

set -o errexit
set -o nounset
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

# shellcheck source=./lib.bash
source "${SCRIPT_DIR}/lib.bash"

readonly PROGRAM="hunt.bash"

# Redirectable so a test, or a second searcher on the same machine, never
# writes into the real state directory.
STATE_ROOT="${FIND_NEEDLE_STATE_HOME:-${XDG_STATE_HOME:-${HOME}/.local/state}}/find-needle"

# A probe consumes the declared haystack, so running it before the searcher has
# said what the haystack is would record a pass over an unstated claim.
readonly DECLARE_REQUIRED_PROBES=("content")

# The EXIT trap outlives the function that creates the scratch directory, so
# the path it removes cannot be a local. A RETURN trap would be worse: it stays
# installed after the function returns and re-fires with the variable already
# out of scope.
SCRATCH_DIR=""

function cleanup() {
    if [ -n "${SCRATCH_DIR}" ]; then
        rm -rf "${SCRATCH_DIR}"
    fi
}

function log_info() {
    echo_stderr "${PROGRAM}: ${*}"
}

function log_warn() {
    echo_stderr "${PROGRAM}: warning: ${*}"
}

function log_next() {
    echo_stderr "${PROGRAM}: next: ${*}"
}

function usage() {
    echo_stderr "${PROGRAM} - run a bounded hunt and keep its audit trail"
    echo_stderr ""
    echo_stderr "  hunt new --type location|predicate --question TEXT --needle TEXT..."
    echo_stderr "           [--predicate executed|last-touched] [--path PATH] [--from-hunt ID]"
    echo_stderr "    Create a hunt. Prints the id."
    echo_stderr ""
    echo_stderr "  hunt adopt --needle TEXT... --question TEXT (--found PATH | --refuted TEXT)"
    echo_stderr "    Start a hunt from a step zero guess, recording its outcome as a"
    echo_stderr "    hypothesis. Records no run and marks no surface searched."
    echo_stderr ""
    echo_stderr "  hunt gate --hunt ID (--surface NAME:reachable|unreachable[:reason])..."
    echo_stderr "  hunt gate --hunt ID --location-default [--with NAME]..."
    echo_stderr "    Freeze the surface list. Mandatory before any run."
    echo_stderr ""
    echo_stderr "  hunt declare --hunt ID --root DIR [--dir NAME]... [--path DIR]..."
    echo_stderr "               [--ext EXT]... [--all] [--exclude-nested-repos]"
    echo_stderr "    Record the searcher's own haystack claim."
    echo_stderr ""
    echo_stderr "  hunt run --hunt ID [--surface NAME] PROBE [probe args]..."
    echo_stderr "    Run a probe and record it. PROBE is names, content, stat,"
    echo_stderr "    shell, transcript, git or witness."
    echo_stderr ""
    echo_stderr "  hunt confirm --hunt ID PATH... [--correction TEXT]..."
    echo_stderr "    Record a path, or every path of a set, as the needle, with its filesystem facts."
    echo_stderr ""
    echo_stderr "  hunt verdict --hunt ID"
    echo_stderr "    Emit FOUND, PROVEN or NOT PROVEN. Refuses while a surface is pending."
    echo_stderr ""
    echo_stderr "  hunt report --hunt ID"
    echo_stderr "    Compose report.md from the verdict and the audit trail."
    echo_stderr ""
    echo_stderr "  hunt list"
    echo_stderr "  hunt show --hunt ID"
    echo_stderr "    Retrace an earlier hunt."
    echo_stderr ""
    echo_stderr "  hunt note --hunt ID --kind fork|decision|dropped|observation|manual-search|filter"
    echo_stderr "            [--run NNN] [--surface NAME] TEXT"
    echo_stderr "    Record a reflection, a fork, or a search made by hand."
    echo_stderr ""
    echo_stderr "  hunt dream --hunt ID < file"
    echo_stderr "    Store the Dreamer's pass verbatim. Never shown as a finding."
    echo_stderr ""
    echo_stderr "  hunt hypothesis --hunt ID --claim TEXT --test TEXT [--status open|refuted|confirmed]"
    echo_stderr "    Record a survivor of the Skeptic's pass, with what would falsify it."
    echo_stderr ""
    echo_stderr "  State lives under FIND_NEEDLE_STATE_HOME, XDG_STATE_HOME or ~/.local/state."
}

function hunt_dir() {
    echo "${STATE_ROOT}/hunts/${1}"
}

function is_known_hunt() {
    [ -f "$(hunt_dir "${1}")/hunt.json" ]
}

function require_hunt() {
    local -r id="${1}"

    if [ -z "${id}" ]; then
        echo_stderr "${PROGRAM}: --hunt ID is required"
        return "${FN_EXIT_USAGE}"
    fi
    if ! is_known_hunt "${id}"; then
        echo_stderr "${PROGRAM}: no such hunt: ${id}"
        echo_stderr "${PROGRAM}: create one with: hunt new --type location --question TEXT --needle TEXT"
        return "${FN_EXIT_USAGE}"
    fi
}

# A slug, not a hash: the id is read by a person retracing a hunt, and the
# first needle is what they remember about it.
function slugify() {
    local text="${1}"
    text="${text,,}"
    text="${text//[^a-z0-9]/-}"
    while [[ "${text}" == *--* ]]; do
        text="${text//--/-}"
    done
    text="${text#-}"
    text="${text%-}"
    echo "${text:0:40}"
}

function write_json() {
    local -r target="${1}"
    local -r content="${2}"

    printf '%s\n' "${content}" >"${target}.tmp" || return 1
    mv "${target}.tmp" "${target}" || return 1
}

function read_json() {
    local -r file="${1}"

    if ! is_readable_file "${file}"; then
        echo_stderr "${PROGRAM}: cannot read ${file}"
        return 1
    fi
    cat "${file}"
}

function surfaces_op() {
    local -r operation="${1}"

    printf '%s' "${operation}" | fn_jq_run surfaces --compact-output
}

# Creates the hunt directory and hunt.json and prints the id. Shared by new and
# adopt, so a hunt that began as a guess at step zero is indistinguishable from
# one started by hand: the difference belongs in the record, not in the shape of
# the hunt.
function create_hunt() {
    local -r type="${1}"
    local -r question="${2}"
    local -r predicate="${3}"
    local -r from_hunt="${4}"
    local -r target="${5}"
    shift 5
    local -r needles=("${@}")

    local stamp slug id directory
    stamp=$(date -u +%Y%m%dT%H%M%SZ) || return 1
    slug=$(slugify "${needles[0]}")
    [ -n "${slug}" ] || slug="hunt"

    # Two hunts started in the same second must not collide, so the id grows a
    # counter rather than silently reusing the directory.
    id="${stamp}-${slug}"
    local suffix=2
    while [ -e "$(hunt_dir "${id}")" ]; do
        id="${stamp}-${slug}-${suffix}"
        suffix=$((suffix + 1))
    done

    directory=$(hunt_dir "${id}")
    mkdir -p "${directory}/runs" || return 1

    local needles_json created record
    needles_json=$(printf '%s\n' "${needles[@]}" |
        jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")') || return 1
    created=$(fn_timestamp) || return 1

    record=$(fn_build_object \
        "id=${id}" \
        "type=${type}" \
        "question=${question}" \
        "needles:=${needles_json}" \
        "predicate=${predicate}" \
        "from_hunt=${from_hunt}" \
        "path=${target}" \
        "created=${created}" \
        "status=open" \
        "verdict:=null" \
        "declared:=null") || return 1

    write_json "${directory}/hunt.json" "${record}" || return 1

    echo "${id}"
}

function cmd_new() {
    local type="" question="" predicate="" from_hunt="" target=""
    local needles=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --type)
            type="${2:-}"
            shift 2
            ;;
        --question)
            question="${2:-}"
            shift 2
            ;;
        --needle)
            needles+=("${2:-}")
            shift 2
            ;;
        --predicate)
            predicate="${2:-}"
            shift 2
            ;;
        --from-hunt)
            from_hunt="${2:-}"
            shift 2
            ;;
        --path)
            target="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt new: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    if [ "${type}" != "location" ] && [ "${type}" != "predicate" ]; then
        echo_stderr "${PROGRAM}: --type must be location or predicate, got '${type}'"
        return "${FN_EXIT_USAGE}"
    fi
    if [ -z "${question}" ]; then
        echo_stderr "${PROGRAM}: --question TEXT is required: say what is being asked"
        return "${FN_EXIT_USAGE}"
    fi
    if [ "${#needles[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: at least one --needle is required"
        return "${FN_EXIT_USAGE}"
    fi
    if [ "${type}" = "predicate" ] && [ -z "${predicate}" ]; then
        echo_stderr "${PROGRAM}: a predicate hunt needs --predicate NAME, such as executed"
        return "${FN_EXIT_USAGE}"
    fi
    if [ -n "${from_hunt}" ] && ! is_known_hunt "${from_hunt}"; then
        echo_stderr "${PROGRAM}: --from-hunt names no such hunt: ${from_hunt}"
        return "${FN_EXIT_USAGE}"
    fi

    # A predicate is asked about a path, not about a description. Without one
    # the hunt would be asking whether something happened to something
    # unspecified, which no surface can answer.
    if [ "${type}" = "predicate" ]; then
        if [ -z "${target}" ] && [ -n "${from_hunt}" ]; then
            target=$(jq --raw-output '.confirmed.path // ""' \
                "$(hunt_dir "${from_hunt}")/hunt.json") || return "${FN_EXIT_INTERNAL}"
            if [ -z "${target}" ]; then
                echo_stderr "${PROGRAM}: ${from_hunt} confirmed no path, so there is nothing to ask a predicate about"
                echo_stderr "${PROGRAM}: finish that hunt with hunt confirm, or give --path PATH"
                return "${FN_EXIT_USAGE}"
            fi
            log_info "the path comes from ${from_hunt}: ${target}"
        fi

        if [ -z "${target}" ]; then
            echo_stderr "${PROGRAM}: a predicate hunt needs the path it is about: --path PATH, or --from-hunt ID of a hunt that found it"
            return "${FN_EXIT_USAGE}"
        fi
    fi

    local id
    id=$(create_hunt "${type}" "${question}" "${predicate}" "${from_hunt}" \
        "${target}" "${needles[@]}") || return "${FN_EXIT_INTERNAL}"

    echo "${id}"
    log_info "hunt ${id} created under $(hunt_dir "${id}")"
    if [ "${type}" = "location" ]; then
        log_next "hunt gate --hunt ${id} --location-default"
    else
        local required
        required=$(surfaces_op "$(fn_build_object "op=required_surfaces" "predicate=${predicate}")" |
            jq --raw-output 'join(", ")') || required=""
        log_info "the ${predicate} predicate has to name: ${required}, and a service surface it cannot reach"
        log_next "hunt gate --hunt ${id} --surface NAME:reachable ... for every surface the question needs"
    fi
}

# The seam between step zero and the machine. find-needle.bash is a guess run
# outside any hunt, and its outcome is worth keeping either way: a hit is a path
# to confirm, a miss refutes the ground it covered and nothing else.
#
# What it records is a hypothesis and an observation. It deliberately records no
# run and marks no surface searched, because a narrow guess is not a pass over
# the filesystem, and letting one count as a pass is exactly how a hunt would
# reach NOT PROVEN without the search the gate was drawn for.
function cmd_adopt() {
    local question="" found="" refuted=""
    local needles=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --question)
            question="${2:-}"
            shift 2
            ;;
        --needle)
            needles+=("${2:-}")
            shift 2
            ;;
        --found)
            found="${2:-}"
            shift 2
            ;;
        --refuted)
            refuted="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt adopt: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    if [ "${#needles[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: at least one --needle is required"
        return "${FN_EXIT_USAGE}"
    fi
    if [ -z "${question}" ]; then
        echo_stderr "${PROGRAM}: --question TEXT is required: say what is being asked"
        return "${FN_EXIT_USAGE}"
    fi
    if [ -n "${found}" ] && [ -n "${refuted}" ]; then
        echo_stderr "${PROGRAM}: --found and --refuted are alternatives: one guess has one outcome"
        return "${FN_EXIT_USAGE}"
    fi
    if [ -z "${found}" ] && [ -z "${refuted}" ]; then
        echo_stderr "${PROGRAM}: hunt adopt needs the outcome of the guess: --found PATH or --refuted TEXT"
        return "${FN_EXIT_USAGE}"
    fi

    # A path that cannot be read is itself a finding, and adopting it would
    # start the hunt from a claim already known to be false.
    local resolved=""
    if [ -n "${found}" ]; then
        if ! resolved=$(cd "$(dirname "${found}")" 2>/dev/null && pwd -P); then
            echo_stderr "${PROGRAM}: --found names no readable path: ${found}"
            return "${FN_EXIT_USAGE}"
        fi
        resolved="${resolved}/$(basename "${found}")"
        if [ ! -e "${resolved}" ]; then
            echo_stderr "${PROGRAM}: --found names no readable path: ${found}"
            return "${FN_EXIT_USAGE}"
        fi
    fi

    local id
    id=$(create_hunt "location" "${question}" "" "" "" "${needles[@]}") ||
        return "${FN_EXIT_INTERNAL}"

    local -r directory=$(hunt_dir "${id}")

    local claim test_text status observation
    if [ -n "${resolved}" ]; then
        claim="the needle is ${resolved}"
        test_text="open it: it does not hold what the description says it holds"
        status="confirmed"
        observation="step zero guessed and hit: ${resolved}"
    else
        claim="${refuted}"
        test_text="a wider pass turns the needle up on ground this guess already covered"
        status="refuted"
        observation="step zero guessed and missed: ${refuted}"
    fi

    local when entry
    when=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    entry=$(fn_build_object \
        "ts=${when}" \
        "claim=${claim}" \
        "test=${test_text}" \
        "status=${status}") || return "${FN_EXIT_INTERNAL}"
    printf '%s\n' "${entry}" >>"${directory}/hypotheses.jsonl" || return "${FN_EXIT_INTERNAL}"

    entry=$(fn_build_object \
        "ts=${when}" \
        "kind=observation" \
        "text=${observation}" \
        "run:=null" \
        "surface=") || return "${FN_EXIT_INTERNAL}"
    printf '%s\n' "${entry}" >>"${directory}/journal.jsonl" || return "${FN_EXIT_INTERNAL}"

    echo "${id}"
    log_info "hunt ${id} adopted the step zero guess as a ${status} hypothesis"
    log_info "no surface is marked searched: a guess bounds nothing"
    log_next "hunt gate --hunt ${id} --location-default"
    if [ -n "${resolved}" ]; then
        log_next "then hunt confirm --hunt ${id} ${resolved} --correction 'what the description got wrong'"
    else
        log_next "then hunt run names --hunt ${id} --needle ${needles[0]}"
    fi
}

function cmd_gate() {
    local id="" location_default="false"
    local specifications=() with=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --surface)
            specifications+=("${2:-}")
            shift 2
            ;;
        --location-default)
            location_default="true"
            shift
            ;;
        --with)
            with+=("${2:-}")
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt gate: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")
    if [ -e "${directory}/surfaces.json" ]; then
        echo_stderr "${PROGRAM}: the surface list for ${id} is already frozen"
        echo_stderr "${PROGRAM}: enumerating surfaces after searching is the contamination the gate exists to prevent"
        echo_stderr "${PROGRAM}: start a new hunt if the question has changed"
        return "${FN_EXIT_USAGE}"
    fi

    local frozen
    if [ "${location_default}" = "true" ]; then
        if [ "${#specifications[@]}" -gt 0 ]; then
            echo_stderr "${PROGRAM}: --location-default and --surface are alternatives, not a pair"
            return "${FN_EXIT_USAGE}"
        fi
        local default_type
        default_type=$(jq --raw-output '.type' "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
        if [ "${default_type}" != "location" ]; then
            echo_stderr "${PROGRAM}: --location-default is for a location hunt; a predicate hunt has to name its surfaces"
            return "${FN_EXIT_USAGE}"
        fi
        local with_json
        with_json=$(array_to_json ${with[@]+"${with[@]}"}) || return "${FN_EXIT_INTERNAL}"
        frozen=$(surfaces_op "$(fn_build_object "op=location_default" "with:=${with_json}")") ||
            return "${FN_EXIT_INTERNAL}"
        if [ "$(jq --raw-output 'type' <<<"${frozen}")" = "object" ]; then
            jq --raw-output '.refusals[]' <<<"${frozen}" | while IFS= read -r refusal; do
                echo_stderr "${PROGRAM}: ${refusal}"
            done
            return "${FN_EXIT_USAGE}"
        fi
    else
        if [ "${#with[@]}" -gt 0 ]; then
            echo_stderr "${PROGRAM}: --with belongs to --location-default; a listed gate names each surface itself"
            return "${FN_EXIT_USAGE}"
        fi
        local entries=() specification name state rest plan reason entry
        for specification in ${specifications[@]+"${specifications[@]}"}; do
            if [[ ! "${specification}" =~ ^(.*):(reachable|unreachable)(:(.*))?$ ]]; then
                echo_stderr "${PROGRAM}: --surface takes NAME:reachable, NAME:reachable:manual or NAME:unreachable:reason"
                echo_stderr "${PROGRAM}: got '${specification}'"
                return "${FN_EXIT_USAGE}"
            fi
            name="${BASH_REMATCH[1]}"
            state="${BASH_REMATCH[2]}"
            rest="${BASH_REMATCH[4]}"

            plan=""
            reason=""
            if [ "${state}" = "reachable" ]; then
                plan="${rest}"
            else
                reason="${rest}"
            fi

            entry=$(fn_build_object \
                "name=${name}" \
                "reachable:=$([ "${state}" = "reachable" ] && echo true || echo false)" \
                "plan=${plan}" \
                "reason=${reason}") || return "${FN_EXIT_INTERNAL}"
            entries+=("${entry}")
        done

        local entries_json operation refusals
        entries_json="[]"
        if [ "${#entries[@]}" -gt 0 ]; then
            entries_json=$(printf '%s\n' "${entries[@]}" |
                jq --slurp --compact-output '.') || return "${FN_EXIT_INTERNAL}"
        fi
        operation=$(fn_build_object "op=refusals" "entries:=${entries_json}") || return "${FN_EXIT_INTERNAL}"

        refusals=$(surfaces_op "${operation}") || return "${FN_EXIT_INTERNAL}"

        # A predicate question needs surfaces the searcher may not have thought
        # of, so the gate names them rather than accepting a narrower list.
        local hunt_type predicate
        hunt_type=$(jq --raw-output '.type' "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
        predicate=$(jq --raw-output '.predicate // ""' "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
        if [ "${hunt_type}" = "predicate" ]; then
            local predicate_operation predicate_refusals
            predicate_operation=$(fn_build_object "op=predicate_refusals" \
                "entries:=${entries_json}" "predicate=${predicate}") || return "${FN_EXIT_INTERNAL}"
            predicate_refusals=$(surfaces_op "${predicate_operation}") || return "${FN_EXIT_INTERNAL}"
            refusals=$(jq --null-input --compact-output --argjson a "${refusals}" \
                --argjson b "${predicate_refusals}" '$a + $b') || return "${FN_EXIT_INTERNAL}"
        fi

        if [ "$(printf '%s' "${refusals}" | jq 'length')" -gt 0 ]; then
            echo_stderr "${PROGRAM}: the surface list is refused:"
            printf '%s' "${refusals}" | jq --raw-output '.[] | "  - " + .' >&2
            echo_stderr "${PROGRAM}: a reachable surface needs a probe or plan 'manual'; a service surface may only be unreachable"
            return "${FN_EXIT_USAGE}"
        fi

        operation=$(fn_build_object "op=freeze" "entries:=${entries_json}") || return "${FN_EXIT_INTERNAL}"
        frozen=$(surfaces_op "${operation}") || return "${FN_EXIT_INTERNAL}"
    fi

    write_json "${directory}/surfaces.json" "$(printf '%s' "${frozen}" | jq '.')" || return "${FN_EXIT_INTERNAL}"

    log_info "the surface list for ${id} is frozen and cannot be changed"
    printf '%s' "${frozen}" | jq --raw-output '.[] | "  " + .name + ": " + (if .reachable then "reachable (" + .plan + ")" else "unreachable (" + .reason + ")" end)' >&2
    log_next "hunt run names --hunt ${id} --needle WORD"
}

function cmd_declare() {
    local id="" root="" all="false" exclude_nested_repos="false"
    local dirs=() paths=() extensions=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --root)
            root="${2:-}"
            shift 2
            ;;
        --dir)
            dirs+=("${2:-}")
            shift 2
            ;;
        --path)
            paths+=("${2:-}")
            shift 2
            ;;
        --ext)
            extensions+=("${2:-}")
            shift 2
            ;;
        --all)
            all="true"
            shift
            ;;
        --exclude-nested-repos)
            exclude_nested_repos="true"
            shift
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt declare: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    if [ -z "${root}" ]; then
        echo_stderr "${PROGRAM}: --root DIR is required: name the tree you believe holds the needle"
        return "${FN_EXIT_USAGE}"
    fi

    local resolved
    if ! resolved=$(cd "${root}" 2>/dev/null && pwd -P); then
        echo_stderr "${PROGRAM}: the declared root is not a readable directory: ${root}"
        echo_stderr "${PROGRAM}: a root that does not exist is itself a finding; drop the claim or correct it"
        return "${FN_EXIT_USAGE}"
    fi

    local dirs_json paths_json extensions_json declared
    dirs_json=$(array_to_json ${dirs[@]+"${dirs[@]}"}) || return "${FN_EXIT_INTERNAL}"
    paths_json=$(array_to_json ${paths[@]+"${paths[@]}"}) || return "${FN_EXIT_INTERNAL}"
    extensions_json=$(array_to_json ${extensions[@]+"${extensions[@]}"}) || return "${FN_EXIT_INTERNAL}"

    local declared_at
    declared_at=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    declared=$(fn_build_object \
        "root=${resolved}" \
        "dirs:=${dirs_json}" \
        "paths:=${paths_json}" \
        "extensions:=${extensions_json}" \
        "all:=${all}" \
        "exclude_nested_repos:=${exclude_nested_repos}" \
        "declared_at=${declared_at}") || return "${FN_EXIT_INTERNAL}"

    local -r directory=$(hunt_dir "${id}")
    local updated
    updated=$(jq --argjson declared "${declared}" '.declared = $declared' "${directory}/hunt.json") ||
        return "${FN_EXIT_INTERNAL}"
    write_json "${directory}/hunt.json" "${updated}" || return "${FN_EXIT_INTERNAL}"

    log_info "the haystack claim for ${id} is recorded: ${resolved}"
    log_next "hunt run content --hunt ${id} --needle WORD"
}

function array_to_json() {
    if [ "${#}" -eq 0 ]; then
        echo "[]"
        return 0
    fi
    printf '%s\n' "${@}" | jq --raw-input --slurp --compact-output 'rtrimstr("\n") | split("\n")'
}

function default_surface_for_probe() {
    case "${1}" in
    names | content | stat | witness)
        echo "filesystem"
        ;;
    shell)
        echo "shell-history"
        ;;
    transcript)
        echo "transcript"
        ;;
    git)
        echo "git"
        ;;
    *)
        return 1
        ;;
    esac
}

# One flag per line, so a value containing a space survives the read loop.
function declaration_flags() {
    local -r directory="${1}"

    jq --raw-output --from-file /dev/stdin "${directory}/hunt.json" <<'FILTER'
.declared
| ["--root", .root]
  + [(.dirs // [])[] | "--dir", .]
  + [(.paths // [])[] | "--path", .]
  + [(.extensions // [])[] | "--ext", .]
  + (if .all then ["--all"] else [] end)
  + (if .exclude_nested_repos then ["--exclude-nested-repos"] else [] end)
| .[]
FILTER
}

# Flags come in families the declaration and the caller can both speak:
# --root; the location family --dir, --path and --all; and --ext. When the
# caller names a family, every declared flag of that family is dropped, and
# the caller's flags are recorded against the declared ones as the departure.
function flag_family() {
    case "${1}" in
    --root) echo "root" ;;
    --dir | --path | --all) echo "location" ;;
    # --any-ext is the same axis as --ext at its widest, so it replaces a
    # declared extension rather than arriving beside it and colliding
    --ext | --any-ext) echo "ext" ;;
    --exclude-nested-repos) echo "nested" ;;
    *) echo "" ;;
    esac
}

function is_valueless_flag() {
    case "${1}" in
    --all | --any-ext | --exclude-nested-repos) return 0 ;;
    *) return 1 ;;
    esac
}

function merge_declared_arguments() {
    local -n merged_ref="${1}"
    local -n departures_ref="${2}"
    local -n caller_ref="${3}"

    local -A caller_families=()
    local -A declared_by_family=()
    local -A caller_by_family=()
    local argument family value
    local index=0
    while ((index < ${#caller_ref[@]})); do
        argument="${caller_ref[index]}"
        family=$(flag_family "${argument}")
        index=$((index + 1))
        [ -n "${family}" ] || continue
        caller_families["${family}"]=1
        value=""
        if ! is_valueless_flag "${argument}" && ((index < ${#caller_ref[@]})); then
            value=" ${caller_ref[index]}"
            index=$((index + 1))
        fi
        caller_by_family["${family}"]="${caller_by_family["${family}"]:-}${caller_by_family["${family}"]:+ }${argument}${value}"
    done

    local kept=()
    index=0
    while ((index < ${#merged_ref[@]})); do
        argument="${merged_ref[index]}"
        family=$(flag_family "${argument}")
        index=$((index + 1))
        value=""
        if ! is_valueless_flag "${argument}" && ((index < ${#merged_ref[@]})); then
            value="${merged_ref[index]}"
            index=$((index + 1))
        fi
        if [ -n "${family}" ] && [ -n "${caller_families["${family}"]+set}" ]; then
            declared_by_family["${family}"]="${declared_by_family["${family}"]:-}${declared_by_family["${family}"]:+ }${argument}${value:+ }${value}"
            continue
        fi
        kept+=("${argument}")
        if ! is_valueless_flag "${argument}"; then
            kept+=("${value}")
        fi
    done
    merged_ref=(${kept[@]+"${kept[@]}"})

    for family in root location ext nested; do
        [ -n "${caller_families["${family}"]+set}" ] || continue
        departures_ref+=("${caller_by_family["${family}"]} (declared ${declared_by_family["${family}"]:-nothing})")
    done
}

function journal_fork() {
    local -r directory="${1}"
    local -r sequence="${2}"
    local -r text="${3}"

    local when run_json entry
    when=$(fn_timestamp) || return 1
    run_json=$(printf '%s' "${sequence}" | jq --raw-input --compact-output '.') || return 1
    entry=$(fn_build_object \
        "ts=${when}" \
        "kind=fork" \
        "text=${text}" \
        "run:=${run_json}" \
        "surface=") || return 1
    printf '%s\n' "${entry}" >>"${directory}/journal.jsonl" || return 1
    log_info "run ${sequence} ${text}; journaled as a fork"
}

function requires_declaration() {
    local -r probe="${1}"
    local required

    for required in "${DECLARE_REQUIRED_PROBES[@]}"; do
        [ "${probe}" = "${required}" ] && return 0
    done

    return 1
}

function cmd_run() {
    local id="" surface="" probe=""
    local probe_args=() departures=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --surface)
            surface="${2:-}"
            shift 2
            ;;
        --*)
            if [ -z "${probe}" ]; then
                echo_stderr "${PROGRAM}: hunt run: unknown option '${1}' before the probe name"
                return "${FN_EXIT_USAGE}"
            fi
            probe_args+=("${1}")
            shift
            ;;
        *)
            if [ -z "${probe}" ]; then
                probe="${1}"
            else
                probe_args+=("${1}")
            fi
            shift
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")

    if [ ! -f "${directory}/surfaces.json" ]; then
        echo_stderr "${PROGRAM}: the surface list for ${id} is not frozen yet"
        echo_stderr "${PROGRAM}: run: hunt gate --hunt ${id} --location-default"
        echo_stderr "${PROGRAM}: the gate comes first because a bounded search needs its bounds named before it starts"
        return "${FN_EXIT_USAGE}"
    fi

    if [ -z "${probe}" ]; then
        echo_stderr "${PROGRAM}: hunt run needs a probe name: names, content, stat, shell, transcript, git or witness"
        return "${FN_EXIT_USAGE}"
    fi

    local declared_args=()
    if requires_declaration "${probe}"; then
        local declared
        declared=$(jq --raw-output '.declared | tostring' "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
        if [ "${declared}" = "null" ]; then
            echo_stderr "${PROGRAM}: the ${probe} probe searches a declared haystack and none is recorded"
            echo_stderr "${PROGRAM}: run: hunt declare --hunt ${id} --root DIR --ext md"
            return "${FN_EXIT_USAGE}"
        fi

        # The probe refuses to default its haystack inside a hunt, so the
        # declaration is what supplies it, and the argv in the audit trail
        # shows the claim the pass was actually made against. A flag family
        # the caller passed replaces the declared one instead of colliding
        # with it, and the departure is journaled below as a fork.
        local flag
        while IFS= read -r flag; do
            [ -n "${flag}" ] || continue
            declared_args+=("${flag}")
        done < <(declaration_flags "${directory}")
        merge_declared_arguments declared_args departures probe_args
    fi

    if [ -z "${surface}" ]; then
        if ! surface=$(default_surface_for_probe "${probe}"); then
            echo_stderr "${PROGRAM}: no such probe: ${probe}"
            echo_stderr "${PROGRAM}: available: names, content, stat, shell, transcript, git, witness"
            return "${FN_EXIT_USAGE}"
        fi
    fi

    local -r probe_path="${SCRIPT_DIR}/probe-${probe}.bash"
    if [ ! -x "${probe_path}" ]; then
        echo_stderr "${PROGRAM}: the ${probe} probe is not installed at ${probe_path}"
        return "${FN_EXIT_USAGE}"
    fi

    local listed
    listed=$(jq --raw-output --arg name "${surface}" \
        '[.[] | select(.name == $name)] | length' "${directory}/surfaces.json") || return "${FN_EXIT_INTERNAL}"
    if [ "${listed}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: '${surface}' is not on the frozen list for ${id}"
        echo_stderr "${PROGRAM}: the list cannot grow after the gate; start a new hunt to search another surface"
        return "${FN_EXIT_USAGE}"
    fi

    local reachable
    reachable=$(jq --raw-output --arg name "${surface}" \
        'first(.[] | select(.name == $name)) | .reachable | tostring' "${directory}/surfaces.json") ||
        return "${FN_EXIT_INTERNAL}"
    if [ "${reachable}" != "true" ]; then
        echo_stderr "${PROGRAM}: '${surface}' was frozen as unreachable, so running a probe on it would contradict the list"
        return "${FN_EXIT_USAGE}"
    fi

    local status=0
    execute_probe_run "${directory}" "${probe}" "${surface}" \
        ${declared_args[@]+"${declared_args[@]}"} \
        ${probe_args[@]+"${probe_args[@]}"} || status="${?}"

    if [ "${status}" -eq "${FN_EXIT_INTERNAL}" ] && [ -z "${LAST_RUN_SEQUENCE}" ]; then
        return "${FN_EXIT_INTERNAL}"
    fi

    local -r sequence="${LAST_RUN_SEQUENCE}"
    local -r records="${directory}/runs/${sequence}-${probe}.jsonl"
    status="${LAST_RUN_EXIT}"

    update_disposition "${directory}" "${surface}" "${status}" "${records}" || return "${FN_EXIT_INTERNAL}"
    if [ "${#departures[@]}" -gt 0 ]; then
        journal_fork "${directory}" "${sequence}" \
            "departed from the declared haystack: ${departures[*]}" || return "${FN_EXIT_INTERNAL}"
    fi

    case "${status}" in
    0 | 1)
        render_run "${records}"
        if [ "${status}" -eq 0 ]; then
            log_info "run ${sequence} found something on ${surface}; recorded as searched"
        else
            log_info "run ${sequence} searched ${surface} and found nothing; recorded as searched"
        fi
        log_next "read the run, then hunt confirm PATH or widen one axis and run again"
        return 0
        ;;
    2)
        log_info "run ${sequence} could not reach ${surface}; recorded as unreachable with its reason"
        log_next "either make the surface reachable and start a new hunt, or continue with the surfaces that are left"
        return 0
        ;;
    "${FN_EXIT_USAGE}")
        log_warn "run ${sequence} was a usage error; ${surface} is still pending"
        return "${FN_EXIT_USAGE}"
        ;;
    *)
        log_warn "run ${sequence} failed with exit ${status}; ${surface} is left pending, not searched"
        log_next "fix the probe or the environment and run it again; a crashed probe is not a searched surface"
        return "${FN_EXIT_INTERNAL}"
        ;;
    esac
}

# Every probe invocation reaches the audit trail through here, so that a run
# recorded by hunt confirm is indistinguishable from one recorded by hunt run.
# Sets LAST_RUN_SEQUENCE and LAST_RUN_EXIT; returns the probe's exit code.
LAST_RUN_SEQUENCE=""
LAST_RUN_EXIT=0

function execute_probe_run() {
    local -r directory="${1}"
    local -r probe="${2}"
    local -r surface="${3}"
    shift 3

    local -r probe_path="${SCRIPT_DIR}/probe-${probe}.bash"

    local sequence
    sequence=$(next_run_number "${directory}") || return "${FN_EXIT_INTERNAL}"

    # A killed probe must not leave a half-written record in the audit trail,
    # so the capture happens outside runs/ and is moved in when it is complete.
    SCRATCH_DIR=$(mktemp -d "${TMPDIR:-/tmp}/hunt-run.XXXXXX") || return "${FN_EXIT_INTERNAL}"

    local started finished status=0
    started=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    local -r started_epoch="${SECONDS}"

    FIND_NEEDLE_HUNT="${directory##*/}" "${probe_path}" \
        "${@}" \
        --surface "${surface}" --format jsonl >"${SCRATCH_DIR}/records.jsonl" || status="${?}"

    finished=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"

    local -r records="${directory}/runs/${sequence}-${probe}.jsonl"
    local -r meta="${directory}/runs/${sequence}-${probe}.meta.json"

    mv "${SCRATCH_DIR}/records.jsonl" "${records}" || return "${FN_EXIT_INTERNAL}"

    local argv_json meta_record
    argv_json=$(array_to_json "${probe_path}" "${@}" \
        --surface "${surface}" --format jsonl) || return "${FN_EXIT_INTERNAL}"
    meta_record=$(fn_build_object \
        "run=${sequence}" \
        "probe=${probe}" \
        "surface=${surface}" \
        "argv:=${argv_json}" \
        "exit:=${status}" \
        "started=${started}" \
        "finished=${finished}" \
        "duration_seconds:=$((SECONDS - started_epoch))") || return "${FN_EXIT_INTERNAL}"
    write_json "${meta}" "${meta_record}" || return "${FN_EXIT_INTERNAL}"

    LAST_RUN_SEQUENCE="${sequence}"
    LAST_RUN_EXIT="${status}"
    return "${status}"
}

readonly JOURNAL_KINDS=("fork" "decision" "dropped" "observation" "manual-search" "filter")

function is_journal_kind() {
    local kind
    for kind in "${JOURNAL_KINDS[@]}"; do
        [ "${1}" = "${kind}" ] && return 0
    done
    return 1
}

function surface_has_probe() {
    local -r name="${1}"
    local probes

    probes=$(surfaces_op '{"op":"probe_surfaces"}') || return 1
    printf '%s' "${probes}" | jq --exit-status --arg n "${name}" 'index($n) != null' >/dev/null 2>&1
}

function cmd_note() {
    local id="" kind="" run="" surface=""
    local words=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --kind)
            kind="${2:-}"
            shift 2
            ;;
        --run)
            run="${2:-}"
            shift 2
            ;;
        --surface)
            surface="${2:-}"
            shift 2
            ;;
        --*)
            echo_stderr "${PROGRAM}: hunt note: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        *)
            words+=("${1}")
            shift
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    if ! is_journal_kind "${kind}"; then
        echo_stderr "${PROGRAM}: --kind must be one of ${JOURNAL_KINDS[*]}, got '${kind}'"
        return "${FN_EXIT_USAGE}"
    fi

    # Arguments or stdin, so a note long enough to be worth writing can be
    # piped in rather than fought with quoting.
    local text
    if [ "${#words[@]}" -gt 0 ]; then
        text="${words[*]}"
    else
        text=$(cat)
    fi

    if [ -z "${text}" ]; then
        echo_stderr "${PROGRAM}: hunt note needs text, as arguments or on stdin"
        return "${FN_EXIT_USAGE}"
    fi

    local -r directory=$(hunt_dir "${id}")

    local run_json="null"
    if [ -n "${run}" ]; then
        if ! is_positive_integer "${run}"; then
            echo_stderr "${PROGRAM}: --run takes a run number, got '${run}'"
            return "${FN_EXIT_USAGE}"
        fi
        local padded
        padded=$(printf '%03d' "${run}")
        if [ -z "$(find "${directory}/runs" -maxdepth 1 -name "${padded}-*.meta.json")" ]; then
            echo_stderr "${PROGRAM}: ${id} has no run ${padded}"
            echo_stderr "${PROGRAM}: see the runs with: hunt show --hunt ${id}"
            return "${FN_EXIT_USAGE}"
        fi
        run_json=$(printf '%s' "${padded}" | jq --raw-input --compact-output '.') ||
            return "${FN_EXIT_INTERNAL}"
    fi

    # A filter is a narrowing the reader applied to a recorded run's output,
    # so it names the run; it stands in for nothing and changes no disposition,
    # which is why it may name a probed surface where manual-search may not.
    if [ "${kind}" = "filter" ] && [ -z "${run}" ]; then
        echo_stderr "${PROGRAM}: --kind filter needs --run NNN: a filter narrows the output of a recorded run"
        return "${FN_EXIT_USAGE}"
    fi

    if [ "${kind}" = "manual-search" ]; then
        if [ -z "${surface}" ]; then
            echo_stderr "${PROGRAM}: --kind manual-search needs --surface NAME: a search of nothing in particular is not a search"
            return "${FN_EXIT_USAGE}"
        fi
        if [ ! -f "${directory}/surfaces.json" ]; then
            echo_stderr "${PROGRAM}: the surface list for ${id} is not frozen yet"
            echo_stderr "${PROGRAM}: run: hunt gate --hunt ${id} --location-default"
            return "${FN_EXIT_USAGE}"
        fi
        if surface_has_probe "${surface}"; then
            echo_stderr "${PROGRAM}: '${surface}' has a probe, so a note must not stand in for a run"
            echo_stderr "${PROGRAM}: run: hunt run $(probe_for_surface "${surface}") --hunt ${id}"
            return "${FN_EXIT_USAGE}"
        fi

        local entry
        entry=$(jq --compact-output --arg name "${surface}" \
            'first(.[] | select(.name == $name)) // null' "${directory}/surfaces.json") ||
            return "${FN_EXIT_INTERNAL}"
        if [ "${entry}" = "null" ]; then
            echo_stderr "${PROGRAM}: '${surface}' is not on the frozen list for ${id}"
            return "${FN_EXIT_USAGE}"
        fi

        # Only a surface the gate froze as reachable with plan 'manual' can be
        # searched by hand. One frozen as unreachable stays unreachable: a note
        # that turned it into a searched surface would let the hunt claim a
        # pass over ground the gate said could not be reached.
        local plan reachable
        reachable=$(printf '%s' "${entry}" | jq --raw-output '.reachable | tostring') ||
            return "${FN_EXIT_INTERNAL}"
        plan=$(printf '%s' "${entry}" | jq --raw-output '.plan // ""') || return "${FN_EXIT_INTERNAL}"

        if [ "${reachable}" != "true" ]; then
            echo_stderr "${PROGRAM}: '${surface}' was frozen as unreachable, so it cannot become a searched surface now"
            echo_stderr "${PROGRAM}: record what you looked at as an observation instead, or start a new hunt that reaches it"
            return "${FN_EXIT_USAGE}"
        fi
        if [ "${plan}" != "manual" ]; then
            echo_stderr "${PROGRAM}: '${surface}' was frozen with plan '${plan}', not 'manual'"
            return "${FN_EXIT_USAGE}"
        fi

        # Exit 0 is what marks a surface searched, and marking is the only
        # state a journal entry may change. It can never mark one unreachable:
        # declaring that after searching is the contamination the gate exists
        # to prevent.
        update_disposition "${directory}" "${surface}" 0 "" || return "${FN_EXIT_INTERNAL}"
    fi

    local when entry
    when=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    entry=$(fn_build_object \
        "ts=${when}" \
        "kind=${kind}" \
        "text=${text}" \
        "run:=${run_json}" \
        "surface=${surface}") || return "${FN_EXIT_INTERNAL}"

    printf '%s\n' "${entry}" >>"${directory}/journal.jsonl" || return "${FN_EXIT_INTERNAL}"

    log_info "journal entry recorded for ${id}, kind ${kind}"
    if [ "${kind}" = "manual-search" ]; then
        log_info "${surface} is now recorded as searched, by hand"
    fi
    log_next "hunt verdict --hunt ${id} when every reachable surface is searched"
}

function cmd_confirm() {
    local id=""
    local targets=() corrections=()

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --correction)
            corrections+=("${2:-}")
            shift 2
            ;;
        --*)
            echo_stderr "${PROGRAM}: hunt confirm: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        *)
            targets+=("${1}")
            shift
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")
    if [ ! -f "${directory}/surfaces.json" ]; then
        echo_stderr "${PROGRAM}: the surface list for ${id} is not frozen yet"
        echo_stderr "${PROGRAM}: run: hunt gate --hunt ${id} --location-default"
        return "${FN_EXIT_USAGE}"
    fi
    if [ "${#targets[@]}" -eq 0 ]; then
        echo_stderr "${PROGRAM}: hunt confirm needs the path you believe is the needle, or every path when the needle is a set"
        return "${FN_EXIT_USAGE}"
    fi
    local -r target="${targets[0]}"

    local root
    root=$(jq --raw-output '.declared.root // ""' "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"

    local run_args=("${targets[@]}")
    if [ -n "${root}" ]; then
        run_args=(--root "${root}" "${targets[@]}")
    fi

    local status=0
    execute_probe_run "${directory}" "stat" "filesystem" "${run_args[@]}" || status="${?}"

    if [ -z "${LAST_RUN_SEQUENCE}" ]; then
        return "${FN_EXIT_INTERNAL}"
    fi
    local -r sequence="${LAST_RUN_SEQUENCE}"
    local -r records="${directory}/runs/${sequence}-stat.jsonl"

    # A confirmation is not a search pass, so it never changes a disposition.
    # Marking the filesystem searched from here would let a hunt reach a
    # verdict without the search the gate was drawn for.
    # probe-stat exits 0 when any path was readable, and a set is confirmed
    # only whole: one member that cannot be read leaves the rest unconfirmed.
    local unreadable
    unreadable=$(fn_jq_run unreadable --raw-output "${records}" | paste --serial --delimiters=,) || return "${FN_EXIT_INTERNAL}"
    if [ "${status}" -ne 0 ] || [ -n "${unreadable}" ]; then
        log_warn "run ${sequence} could not read ${unreadable:-${target}}; nothing is confirmed"
        log_next "a path that does not exist is itself a finding: correct it, or keep searching"
        return "${FN_EXIT_NOTHING}"
    fi

    local corrections_json paths_json
    corrections_json=$(array_to_json ${corrections[@]+"${corrections[@]}"}) || return "${FN_EXIT_INTERNAL}"
    paths_json=$(array_to_json "${targets[@]}") || return "${FN_EXIT_INTERNAL}"

    # path stays the first of the set, so a predicate hunt and every older
    # reader still find one path where they expect it
    local confirmed_at confirmed updated
    confirmed_at=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    confirmed=$(fn_build_object \
        "path=${target}" \
        "paths:=${paths_json}" \
        "run=${sequence}" \
        "corrections:=${corrections_json}" \
        "confirmed_at=${confirmed_at}") || return "${FN_EXIT_INTERNAL}"

    updated=$(jq --argjson confirmed "${confirmed}" '.confirmed = $confirmed' "${directory}/hunt.json") ||
        return "${FN_EXIT_INTERNAL}"
    write_json "${directory}/hunt.json" "${updated}" || return "${FN_EXIT_INTERNAL}"

    render_run "${records}"
    if [ "${#targets[@]}" -eq 1 ]; then
        log_info "${target} is confirmed, with its filesystem facts in run ${sequence}"
    else
        log_info "${#targets[@]} paths are confirmed as the needle, with their filesystem facts in run ${sequence}"
    fi

    if [ "${#corrections[@]}" -eq 0 ]; then
        log_warn "no correction recorded yet: say what was wrong about the original description"
        log_next "hunt confirm --hunt ${id} ${target} --correction 'what the description got wrong'"
    else
        log_next "hunt verdict --hunt ${id}"
    fi
}

function cmd_verdict() {
    local id=""

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt verdict: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")
    if [ ! -f "${directory}/surfaces.json" ]; then
        echo_stderr "${PROGRAM}: the surface list for ${id} is not frozen yet, so there are no bounds to report"
        echo_stderr "${PROGRAM}: run: hunt gate --hunt ${id} --location-default"
        return "${FN_EXIT_USAGE}"
    fi

    local hunt_json surfaces_json runs_json question decided
    hunt_json=$(read_json "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
    surfaces_json=$(read_json "${directory}/surfaces.json") || return "${FN_EXIT_INTERNAL}"
    runs_json=$(collect_runs "${directory}") || return "${FN_EXIT_INTERNAL}"

    question=$(fn_build_object \
        "hunt:=${hunt_json}" \
        "surfaces:=${surfaces_json}" \
        "runs:=${runs_json}") || return "${FN_EXIT_INTERNAL}"

    decided=$(printf '%s' "${question}" | fn_jq_run verdict --compact-output) || return "${FN_EXIT_INTERNAL}"

    local verdict
    verdict=$(printf '%s' "${decided}" | jq --raw-output '.verdict | tostring') || return "${FN_EXIT_INTERNAL}"

    if [ "${verdict}" = "null" ]; then
        local reason
        reason=$(printf '%s' "${decided}" | jq --raw-output '.refused_reason') || return "${FN_EXIT_INTERNAL}"
        echo_stderr "${PROGRAM}: no verdict yet: ${reason}"
        local hunt_type
        hunt_type=$(printf '%s' "${hunt_json}" | jq --raw-output '.type') || return "${FN_EXIT_INTERNAL}"
        printf '%s' "${decided}" | jq --raw-output '.refused[]' | while IFS= read -r surface; do
            echo_stderr "${PROGRAM}:   ${surface}: clear it with hunt run $(probe_for_surface "${surface}" "${hunt_type}") --hunt ${id}"
        done
        log_next "clear every surface above, then run hunt verdict again"
        return "${FN_EXIT_NOTHING}"
    fi

    local decided_at record
    decided_at=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    record=$(printf '%s' "${decided}" | jq --compact-output \
        --arg id "${id}" --arg at "${decided_at}" \
        '. + {id: $id, decided_at: $at}') || return "${FN_EXIT_INTERNAL}"

    write_json "${directory}/verdict.json" "$(printf '%s' "${record}" | jq '.')" || return "${FN_EXIT_INTERNAL}"

    local updated
    updated=$(jq --arg verdict "${verdict}" '.verdict = $verdict | .status = "closed"' \
        "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
    write_json "${directory}/hunt.json" "${updated}" || return "${FN_EXIT_INTERNAL}"

    echo "${verdict}"
    printf '%s' "${record}" | jq --raw-output '.statement'
    if [ "${verdict}" = "NOT PROVEN" ]; then
        echo "surfaces:"
        printf '%s' "${record}" | jq --raw-output '.surface_lines[]'
    fi

    log_info "the verdict for ${id} is recorded in verdict.json"
    log_next "hunt report --hunt ${id}"
}

# The runs assembled for report.jq and verdict.jq: metadata paired with the
# records it describes, because a report has to say which run a fact came from.
function collect_runs() {
    local -r directory="${1}"
    local entries=()
    local meta records entry

    while IFS= read -r meta; do
        [ -n "${meta}" ] || continue
        records="${meta%.meta.json}.jsonl"
        if is_readable_file "${records}"; then
            entry=$(jq --slurp --compact-output --slurpfile meta "${meta}" \
                '{meta: $meta[0], records: .}' "${records}") || return 1
        else
            entry=$(jq --compact-output '{meta: ., records: []}' "${meta}") || return 1
        fi
        entries+=("${entry}")
    done < <(find "${directory}/runs" -maxdepth 1 -name '*.meta.json' | sort)

    if [ "${#entries[@]}" -eq 0 ]; then
        echo "[]"
        return 0
    fi

    printf '%s\n' "${entries[@]}" | jq --slurp --compact-output '.'
}

# Register 3 runs in two passes, both written by the agent. The Dreamer
# produces a story connecting the evidence and is allowed to be wrong; the
# Skeptic reads it cold and keeps only what is testable. The fence that makes
# being wrong safe is that report.jq never reads this file, only points at it,
# so there is deliberately no flag to include it.
function cmd_dream() {
    local id=""

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt dream: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")
    if [ -e "${directory}/dream.md" ]; then
        echo_stderr "${PROGRAM}: ${id} already has a Dreamer's pass, and there is one per hunt"
        echo_stderr "${PROGRAM}: a second pass written after reading the first is the Skeptic's job: hunt hypothesis"
        return "${FN_EXIT_USAGE}"
    fi

    cat >"${directory}/dream.md.tmp" || return "${FN_EXIT_INTERNAL}"
    if [ ! -s "${directory}/dream.md.tmp" ]; then
        rm -f "${directory}/dream.md.tmp"
        echo_stderr "${PROGRAM}: hunt dream reads the pass from stdin and it was empty"
        return "${FN_EXIT_USAGE}"
    fi
    mv "${directory}/dream.md.tmp" "${directory}/dream.md" || return "${FN_EXIT_INTERNAL}"

    log_info "the Dreamer's pass for ${id} is stored verbatim and will never be shown as a finding"
    log_next "read it cold, then record each survivor with hunt hypothesis --claim TEXT --test TEXT"
}

function cmd_hypothesis() {
    local id="" claim="" test_text="" status="open"

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        --claim)
            claim="${2:-}"
            shift 2
            ;;
        --test)
            test_text="${2:-}"
            shift 2
            ;;
        --status)
            status="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt hypothesis: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    if [ -z "${claim}" ]; then
        echo_stderr "${PROGRAM}: --claim TEXT is required"
        return "${FN_EXIT_USAGE}"
    fi

    local -r directory=$(hunt_dir "${id}")
    local -r file="${directory}/hypotheses.jsonl"

    # Recording a claim again is how its status changes, so the earlier entry
    # is replaced and its test kept when none is given.
    local existing_test=""
    if is_readable_file "${file}"; then
        existing_test=$(OP="existing_test" CLAIM="${claim}" jq --raw-output --slurp \
            --from-file "${SCRIPT_DIR}/jq/hypothesis.jq" "${file}") || return "${FN_EXIT_INTERNAL}"
    fi
    if [ -z "${test_text}" ]; then
        test_text="${existing_test}"
    fi

    # A claim with no way to be wrong is not a hypothesis, it is a story, and
    # stories belong in dream.md where being wrong is safe.
    if [ -z "${test_text}" ]; then
        echo_stderr "${PROGRAM}: --test TEXT is required: say what would show this claim to be false"
        echo_stderr "${PROGRAM}: a claim with no falsification test belongs in the Dreamer's pass, not in register 3"
        return "${FN_EXIT_USAGE}"
    fi

    case "${status}" in
    open | refuted | confirmed) ;;
    *)
        echo_stderr "${PROGRAM}: --status must be open, refuted or confirmed, got '${status}'"
        return "${FN_EXIT_USAGE}"
        ;;
    esac

    local when entry
    when=$(fn_timestamp) || return "${FN_EXIT_INTERNAL}"
    entry=$(fn_build_object \
        "ts=${when}" \
        "claim=${claim}" \
        "test=${test_text}" \
        "status=${status}") || return "${FN_EXIT_INTERNAL}"

    if [ -n "${existing_test}" ]; then
        local rewritten
        rewritten=$(OP="replace" CLAIM="${claim}" ENTRY="${entry}" jq --compact-output --slurp \
            --from-file "${SCRIPT_DIR}/jq/hypothesis.jq" "${file}") || return "${FN_EXIT_INTERNAL}"
        printf '%s\n' "${rewritten}" >"${file}" || return "${FN_EXIT_INTERNAL}"
        log_info "hypothesis updated for ${id} to ${status}, in place"
    else
        printf '%s\n' "${entry}" >>"${file}" || return "${FN_EXIT_INTERNAL}"
        log_info "hypothesis recorded for ${id} as ${status}, with its falsification test"
    fi
    log_next "hunt report --hunt ${id}"
}

function jsonl_to_json() {
    local -r file="${1}"

    if ! is_readable_file "${file}"; then
        echo "[]"
        return 0
    fi
    jq --slurp --compact-output '.' "${file}"
}

function cmd_report() {
    local id=""

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        *)
            echo_stderr "${PROGRAM}: hunt report: unknown option '${1}'"
            return "${FN_EXIT_USAGE}"
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")
    if [ ! -f "${directory}/verdict.json" ]; then
        echo_stderr "${PROGRAM}: ${id} has no verdict yet, and a report without one would bury the answer"
        echo_stderr "${PROGRAM}: run: hunt verdict --hunt ${id}"
        return "${FN_EXIT_NOTHING}"
    fi

    local hunt_json surfaces_json verdict_json runs_json composed
    local journal_json hypotheses_json dream_path
    hunt_json=$(read_json "${directory}/hunt.json") || return "${FN_EXIT_INTERNAL}"
    surfaces_json=$(read_json "${directory}/surfaces.json") || return "${FN_EXIT_INTERNAL}"
    verdict_json=$(read_json "${directory}/verdict.json") || return "${FN_EXIT_INTERNAL}"
    runs_json=$(collect_runs "${directory}") || return "${FN_EXIT_INTERNAL}"
    journal_json=$(jsonl_to_json "${directory}/journal.jsonl") || return "${FN_EXIT_INTERNAL}"
    hypotheses_json=$(jsonl_to_json "${directory}/hypotheses.jsonl") || return "${FN_EXIT_INTERNAL}"

    # the path, never the content: the fence that lets the Dreamer be wrong
    dream_path="null"
    if is_readable_file "${directory}/dream.md"; then
        dream_path=$(printf '%s' "${directory}/dream.md" | jq --raw-input --compact-output '.') ||
            return "${FN_EXIT_INTERNAL}"
    fi

    composed=$(fn_build_object \
        "hunt:=${hunt_json}" \
        "surfaces:=${surfaces_json}" \
        "verdict:=${verdict_json}" \
        "runs:=${runs_json}" \
        "journal:=${journal_json}" \
        "hypotheses:=${hypotheses_json}" \
        "dream:=${dream_path}") || return "${FN_EXIT_INTERNAL}"

    printf '%s' "${composed}" | fn_jq_run report --raw-output >"${directory}/report.md.tmp" ||
        return "${FN_EXIT_INTERNAL}"
    mv "${directory}/report.md.tmp" "${directory}/report.md" || return "${FN_EXIT_INTERNAL}"

    head --lines=1 "${directory}/report.md"
    echo "${directory}/report.md"

    log_info "the report for ${id} is composed"
    log_next "read it, then hand the verdict line to whoever asked"
}

function cmd_list() {
    local directory id
    local found=0

    if [ ! -d "${STATE_ROOT}/hunts" ]; then
        log_info "no hunts yet under ${STATE_ROOT}/hunts"
        return 0
    fi

    while IFS= read -r directory; do
        [ -n "${directory}" ] || continue
        [ -f "${directory}/hunt.json" ] || continue
        id="${directory##*/}"
        jq --raw-output '[.id, .type, .status, (.verdict // "open")] | join("\t")' \
            "${directory}/hunt.json" || return "${FN_EXIT_INTERNAL}"
        found=$((found + 1))
    done < <(find "${STATE_ROOT}/hunts" -maxdepth 1 -mindepth 1 -type d | sort)

    if [ "${found}" -eq 0 ]; then
        log_info "no hunts yet under ${STATE_ROOT}/hunts"
    fi
}

function cmd_show() {
    local id=""

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        --hunt)
            id="${2:-}"
            shift 2
            ;;
        *)
            if [ -z "${id}" ]; then
                id="${1}"
                shift
            else
                echo_stderr "${PROGRAM}: hunt show: unknown option '${1}'"
                return "${FN_EXIT_USAGE}"
            fi
            ;;
        esac
    done

    require_hunt "${id}" || return "${?}"

    local -r directory=$(hunt_dir "${id}")

    jq --raw-output '"hunt: " + .id, "type: " + .type, "question: " + .question, "needles: " + (.needles | join(", ")), "status: " + .status, "verdict: " + (.verdict // "none yet"), "declared: " + (if .declared then .declared.root else "not declared" end), "confirmed: " + (if .confirmed then ((.confirmed.paths // [.confirmed.path]) | join(", ")) else "nothing confirmed" end)' \
        "${directory}/hunt.json" || return "${FN_EXIT_INTERNAL}"

    echo "surfaces:"
    if [ -f "${directory}/surfaces.json" ]; then
        jq --raw-output '.[] | "  " + .name + ": " + .disposition + (if .reason then " (" + .reason + ")" else "" end)' \
            "${directory}/surfaces.json" || return "${FN_EXIT_INTERNAL}"
    else
        echo "  not frozen yet"
    fi

    echo "runs:"
    local runs
    runs=$(collect_run_metadata "${directory}") || return "${FN_EXIT_INTERNAL}"
    if [ "$(printf '%s' "${runs}" | jq 'length')" -eq 0 ]; then
        echo "  none recorded"
    else
        printf '%s' "${runs}" | jq --raw-output '.[] | "  " + .run + " " + .probe + " on " + .surface + " exit " + (.exit | tostring)' ||
            return "${FN_EXIT_INTERNAL}"
    fi

    echo "journal:"
    if is_readable_file "${directory}/journal.jsonl"; then
        jq --raw-output '"  " + .ts + "  " + .kind + (if .run then " (run " + .run + ")" else "" end) + ": " + .text' \
            "${directory}/journal.jsonl" || return "${FN_EXIT_INTERNAL}"
    else
        echo "  none recorded"
    fi
}

function probe_for_surface() {
    local -r hunt_type="${2:-location}"

    case "${1}" in
    filesystem)
        # a predicate hunt searches the filesystem for what happened, not for
        # where the needle is, and those are different probes
        if [ "${hunt_type}" = "predicate" ]; then
            echo "witness"
        else
            # Not names, however wide it walks: it reads no file, so it cannot
            # clear the surface. Only a content pass with every axis at its
            # widest sweeps the filesystem.
            echo "content --all --any-ext"
        fi
        ;;
    shell-history)
        echo "shell"
        ;;
    transcript)
        echo "transcript"
        ;;
    git)
        echo "git"
        ;;
    *)
        echo "note --kind manual-search --surface ${1}"
        ;;
    esac
}

function collect_run_metadata() {
    local -r directory="${1}"
    local metadata=()
    local file

    while IFS= read -r file; do
        [ -n "${file}" ] || continue
        metadata+=("${file}")
    done < <(find "${directory}/runs" -maxdepth 1 -name '*.meta.json' | sort)

    if [ "${#metadata[@]}" -eq 0 ]; then
        echo "[]"
        return 0
    fi

    jq --slurp --compact-output '.' "${metadata[@]}"
}

function next_run_number() {
    local -r directory="${1}"
    local count

    count=$(find "${directory}/runs" -maxdepth 1 -name '*.jsonl' | wc -l | tr -d ' ') || return 1
    printf '%03d\n' "$((count + 1))"
}

function update_disposition() {
    local -r directory="${1}"
    local -r surface="${2}"
    local -r status="${3}"
    local -r records="${4}"

    local reason=""
    if [ "${status}" -eq 2 ] && is_readable_file "${records}"; then
        reason=$(jq --raw-output --slurp \
            '[.[] | select(.type == "reason") | .reason] | first // ""' "${records}") || reason=""
    fi

    local surfaces operation updated
    surfaces=$(read_json "${directory}/surfaces.json") || return 1
    operation=$(fn_build_object \
        "op=mark" \
        "surfaces:=${surfaces}" \
        "name=${surface}" \
        "exit:=${status}" \
        "reason=${reason}") || return 1
    updated=$(surfaces_op "${operation}") || return 1

    write_json "${directory}/surfaces.json" "$(printf '%s' "${updated}" | jq '.')"
}

function render_run() {
    local -r records="${1}"

    [ -s "${records}" ] || return 0
    fn_jq_run render --raw-output --slurp "${records}" || true
}

function main() {
    if [ "${#}" -eq 0 ]; then
        usage
        return "${FN_EXIT_USAGE}"
    fi

    local -r subcommand="${1}"
    shift

    case "${subcommand}" in
    new)
        cmd_new "${@}"
        ;;
    adopt)
        cmd_adopt "${@}"
        ;;
    gate)
        cmd_gate "${@}"
        ;;
    declare)
        cmd_declare "${@}"
        ;;
    run)
        cmd_run "${@}"
        ;;
    confirm)
        cmd_confirm "${@}"
        ;;
    verdict)
        cmd_verdict "${@}"
        ;;
    report)
        cmd_report "${@}"
        ;;
    list)
        cmd_list "${@}"
        ;;
    show)
        cmd_show "${@}"
        ;;
    note)
        cmd_note "${@}"
        ;;
    dream)
        cmd_dream "${@}"
        ;;
    hypothesis)
        cmd_hypothesis "${@}"
        ;;
    --help | help)
        usage
        ;;
    *)
        echo_stderr "${PROGRAM}: unknown subcommand '${subcommand}'"
        usage
        return "${FN_EXIT_USAGE}"
        ;;
    esac
}

trap cleanup EXIT

fn_preflight fd rg sort || exit "${FN_EXIT_INTERNAL}"
main "${@}" || exit "${?}"
