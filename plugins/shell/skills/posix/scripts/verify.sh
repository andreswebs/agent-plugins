#!/bin/sh
# Verify POSIX sh files: lint them on the host, then syntax-check and run them
# under dash and busybox ash, each in its own container.
#
# Usage: verify.sh [-r COMMAND] FILE...
#
# Run from the project root. Each FILE is a path relative to it. A FILE named
# *_test.sh is also executed under each shell and passes when it exits 0.
#
#   -r COMMAND  run COMMAND under each shell and pass only when both shells
#               produce the same stdout and the same exit status
#   -h          show this help
#
# Environment:
#   POSIX_VERIFY_RUNTIME     container CLI (default: docker, then podman)
#   POSIX_VERIFY_DASH_IMAGE  image whose sh is dash (default: debian:stable-slim)
#   POSIX_VERIFY_ASH_IMAGE   image whose sh is busybox ash (default: busybox:stable)
#   POSIX_VERIFY_NETWORK     container network (default: none)
#
# The project root is mounted read-only at /work, so a test writes its scratch
# files under /tmp.
#
# Stdout carries one tab-separated line per check:
#   STATUS  TARGET  CHECK  SUBJECT
# STATUS is PASS, FAIL or SKIP. TARGET is host, dash, ash or dash+ash. CHECK
# names the check: shellcheck, shfmt, syntax, test or run. Output of a failed
# check goes to stderr.
#
# Exit status:
#   0  every check passed, including the runs under both shells
#   1  at least one check failed
#   2  usage error or missing required command
#   3  nothing failed, but a shell could not be run in a container, so the
#      files are linted and at most syntax-checked: portability is unverified

set -o errexit
set -o nounset

readonly VERIFY_DASH_IMAGE="${POSIX_VERIFY_DASH_IMAGE:-debian:stable-slim}"
readonly VERIFY_ASH_IMAGE="${POSIX_VERIFY_ASH_IMAGE:-busybox:stable}"
readonly VERIFY_NETWORK="${POSIX_VERIFY_NETWORK:-none}"

VERIFY_RUNTIME=''
VERIFY_DASH_MODE='none'
VERIFY_ASH_MODE='none'
VERIFY_FAILED=0
VERIFY_UNVERIFIED=0

echo_stderr() {
    printf '%s\n' "${*}" >&2
}

usage() {
    cat >&2 <<'EOF'
verify.sh - lint POSIX sh files and run them under dash and busybox ash

Usage:
  verify.sh [-r COMMAND] FILE...
  verify.sh -h

Options:
  -r COMMAND
    Run COMMAND under each shell; pass only when stdout and exit status match

  -h
    Show this help

Exit status:
  0 all passed, 1 a check failed, 2 usage error, 3 passed but unverified
EOF
}

is_cmd_available() {
    command -v "${1}" >/dev/null 2>&1
}

report() {
    printf '%s\t%s\t%s\t%s\n' "${1}" "${2}" "${3}" "${4}"
    case "${1}" in
    FAIL) VERIFY_FAILED=1 ;;
    SKIP) VERIFY_UNVERIFIED=1 ;;
    esac
}

show_output() {
    [ -n "${1}" ] || return 0
    printf '%s\n' "${1}" | sed 's/^/    /' >&2
}

run_check() {
    _run_check_target="${1}"
    _run_check_name="${2}"
    _run_check_subject="${3}"
    shift 3

    if _run_check_output=$("${@}" 2>&1); then
        report PASS "${_run_check_target}" "${_run_check_name}" "${_run_check_subject}"
    else
        report FAIL "${_run_check_target}" "${_run_check_name}" "${_run_check_subject}"
        show_output "${_run_check_output}"
    fi
}

target_image() {
    case "${1}" in
    dash) printf '%s\n' "${VERIFY_DASH_IMAGE}" ;;
    ash) printf '%s\n' "${VERIFY_ASH_IMAGE}" ;;
    esac
}

target_mode() {
    case "${1}" in
    dash) printf '%s\n' "${VERIFY_DASH_MODE}" ;;
    ash) printf '%s\n' "${VERIFY_ASH_MODE}" ;;
    esac
}

in_container() {
    _in_container_image=$(target_image "${1}")
    shift
    "${VERIFY_RUNTIME}" run --rm \
        --network "${VERIFY_NETWORK}" \
        --volume "${PWD}:/work:ro" \
        --workdir /work \
        "${_in_container_image}" "${@}"
}

target_sh() {
    _target_sh_target="${1}"
    shift
    case "$(target_mode "${_target_sh_target}")" in
    container) in_container "${_target_sh_target}" sh "${@}" ;;
    local-dash) dash "${@}" ;;
    local-ash) busybox ash "${@}" ;;
    *) return 1 ;;
    esac
}

find_runtime() {
    for _find_runtime_candidate in "${POSIX_VERIFY_RUNTIME:-docker}" podman; do
        if is_cmd_available "${_find_runtime_candidate}" &&
            "${_find_runtime_candidate}" info >/dev/null 2>&1; then
            VERIFY_RUNTIME="${_find_runtime_candidate}"
            return 0
        fi
        [ -z "${POSIX_VERIFY_RUNTIME:-}" ] || break
    done
    return 1
}

resolve_target() {
    _resolve_target_name="${1}"
    _resolve_target_mode='none'

    if [ -n "${VERIFY_RUNTIME}" ] &&
        in_container "${_resolve_target_name}" true >/dev/null 2>&1; then
        _resolve_target_mode='container'
    else
        case "${_resolve_target_name}" in
        dash) ! is_cmd_available dash || _resolve_target_mode='local-dash' ;;
        ash) ! is_cmd_available busybox || _resolve_target_mode='local-ash' ;;
        esac
    fi

    case "${_resolve_target_name}" in
    dash) VERIFY_DASH_MODE="${_resolve_target_mode}" ;;
    ash) VERIFY_ASH_MODE="${_resolve_target_mode}" ;;
    esac

    case "${_resolve_target_mode}" in
    container)
        echo_stderr "${_resolve_target_name}: $(target_image "${_resolve_target_name}") via ${VERIFY_RUNTIME}"
        ;;
    none)
        echo_stderr "${_resolve_target_name}: no container and no local shell, nothing will run under it"
        ;;
    *)
        echo_stderr "${_resolve_target_name}: container unavailable, syntax check only with the local shell"
        ;;
    esac
}

check_target() {
    _check_target_name="${1}"
    shift
    _check_target_mode=$(target_mode "${_check_target_name}")

    for _check_target_file in "${@}"; do
        if [ "${_check_target_mode}" = 'none' ]; then
            report SKIP "${_check_target_name}" syntax "${_check_target_file}"
        else
            run_check "${_check_target_name}" syntax "${_check_target_file}" \
                target_sh "${_check_target_name}" -n "${_check_target_file}"
        fi

        case "${_check_target_file}" in
        *_test.sh) ;;
        *) continue ;;
        esac

        if [ "${_check_target_mode}" = 'container' ]; then
            run_check "${_check_target_name}" test "${_check_target_file}" \
                target_sh "${_check_target_name}" "${_check_target_file}"
        else
            report SKIP "${_check_target_name}" test "${_check_target_file}"
        fi
    done
}

check_run() {
    _check_run_command="${1}"

    if [ "${VERIFY_DASH_MODE}" != 'container' ] || [ "${VERIFY_ASH_MODE}" != 'container' ]; then
        report SKIP dash+ash run "${_check_run_command}"
        return 0
    fi

    _check_run_dash_status=0
    _check_run_dash_output=$(target_sh dash -c "${_check_run_command}") || _check_run_dash_status="${?}"
    _check_run_ash_status=0
    _check_run_ash_output=$(target_sh ash -c "${_check_run_command}") || _check_run_ash_status="${?}"

    if [ "${_check_run_dash_status}" = "${_check_run_ash_status}" ] &&
        [ "${_check_run_dash_output}" = "${_check_run_ash_output}" ]; then
        report PASS dash+ash run "status=${_check_run_dash_status}: ${_check_run_command}"
        return 0
    fi

    report FAIL dash+ash run "${_check_run_command}"
    echo_stderr "    dash: status=${_check_run_dash_status}"
    show_output "${_check_run_dash_output}"
    echo_stderr "    ash: status=${_check_run_ash_status}"
    show_output "${_check_run_ash_output}"
}

check_dependencies() {
    _check_dependencies_missing=''
    for _check_dependencies_cmd in shellcheck shfmt; do
        is_cmd_available "${_check_dependencies_cmd}" ||
            _check_dependencies_missing="${_check_dependencies_missing} ${_check_dependencies_cmd}"
    done
    if [ -n "${_check_dependencies_missing}" ]; then
        echo_stderr "missing required commands:${_check_dependencies_missing}"
        return 1
    fi
}

check_files() {
    _check_files_bad=0
    for _check_files_file in "${@}"; do
        case "${_check_files_file}" in
        /* | ../* | */../* | -*)
            echo_stderr "not a path relative to the working directory: ${_check_files_file}"
            _check_files_bad=1
            continue
            ;;
        esac
        if [ ! -f "${_check_files_file}" ] || [ ! -r "${_check_files_file}" ]; then
            echo_stderr "not a readable file: ${_check_files_file}"
            _check_files_bad=1
        fi
    done
    [ "${_check_files_bad}" -eq 0 ]
}

main() {
    _main_run_command=''

    while [ "${#}" -gt 0 ]; do
        case "${1}" in
        -h | --help)
            usage
            exit 0
            ;;
        -r)
            if [ "${#}" -lt 2 ]; then
                echo_stderr "verify.sh: -r needs a command"
                exit 2
            fi
            _main_run_command="${2}"
            shift 2
            ;;
        --)
            shift
            break
            ;;
        -?*)
            echo_stderr "verify.sh: invalid option: ${1}"
            exit 2
            ;;
        *) break ;;
        esac
    done

    if [ "${#}" -eq 0 ]; then
        usage
        exit 2
    fi

    check_files "${@}" || exit 2
    check_dependencies || exit 2

    for _main_file in "${@}"; do
        run_check host shellcheck "${_main_file}" \
            shellcheck --shell=sh --external-sources "${_main_file}"
        run_check host shfmt "${_main_file}" \
            shfmt --language-dialect posix --indent 4 --diff "${_main_file}"
    done

    find_runtime || echo_stderr "no container runtime responds (tried ${POSIX_VERIFY_RUNTIME:-docker, podman})"
    resolve_target dash
    resolve_target ash

    check_target dash "${@}"
    check_target ash "${@}"

    [ -z "${_main_run_command}" ] || check_run "${_main_run_command}"

    if [ "${VERIFY_FAILED}" -ne 0 ]; then
        echo_stderr "FAILED: see the FAIL lines above"
        exit 1
    fi
    if [ "${VERIFY_UNVERIFIED}" -ne 0 ] ||
        [ "${VERIFY_DASH_MODE}" != 'container' ] || [ "${VERIFY_ASH_MODE}" != 'container' ]; then
        echo_stderr "UNVERIFIED: lint passed, but nothing was run under both dash and busybox ash"
        exit 3
    fi
    echo_stderr "verified under dash and busybox ash"
}

[ -n "${POSIX_VERIFY_SOURCED:-}" ] || main "${@}"
