# Leveled Logging

**Trigger:** the script has more than a handful of functions, or runs long enough that an operator will tail it. Below that, the Floor's `echo_stderr` is the whole requirement.

Copy this family into the project. It writes every line to stderr, filters by severity taken from the environment, and stamps each line with a UTC timestamp and the script name.

Replace the `MYTOOL_` prefix with the project's own.

```sh
echo_stderr() {
    printf '%s\n' "${*}" >&2
}

log_level_to_num() {
    # See: https://opentelemetry.io/docs/specs/otel/logs/data-model/#field-severitynumber
    case "${1}" in
    trace) printf '1\n' ;;
    debug) printf '5\n' ;;
    info) printf '9\n' ;;
    warn) printf '13\n' ;;
    error) printf '17\n' ;;
    fatal) printf '21\n' ;;
    *) printf '9\n' ;;
    esac
}

log() {
    _log_threshold=$(printf '%s' "${MYTOOL_LOG_LEVEL:-${OTEL_LOG_LEVEL:-info}}" | tr '[:upper:]' '[:lower:]')
    _log_level=$(printf '%s' "${1}" | tr '[:upper:]' '[:lower:]')

    if [ "$(log_level_to_num "${_log_level}")" -ge "$(log_level_to_num "${_log_threshold}")" ]; then
        echo_stderr "[$(date -u '+%Y-%m-%dT%H:%M:%SZ')] [${_log_level}] [${0##*/}] ${2}"
    fi
}

log_trace() {
    log trace "${1:-}"
}

log_debug() {
    log debug "${1:-}"
}

log_info() {
    log info "${1:-}"
}

log_warn() {
    log warn "${1:-}"
}

log_error() {
    log error "${1:-}"
}

log_fatal() {
    log fatal "${1:-}"
}
```

## Notes

There is no `FUNCNAME` in POSIX sh, so a line cannot name the function that logged it. Where that matters, the caller says so in the message: `log_error "mytool_fetch: empty response"`.

Severity numbers come from the OpenTelemetry log data model, so levels compare numerically, and an unknown level degrades to `info` instead of silencing output.

Reading `OTEL_LOG_LEVEL` as the fallback lets a script inherit whatever level the surrounding tooling already set, with the project-specific variable taking precedence.

The timestamp format uses only conversions POSIX `date` specifies. `-u` keeps it unambiguous without `%z`, which is outside the 2018 specification.

`log_fatal` reports; it does not exit. The caller decides whether a fatal condition returns non-zero or terminates the process, which keeps the family usable from a sourced library.

Each logged line costs a few forks for `tr` and `date`. A loop that logs per item at `debug` pays that even when the line is filtered out; guard a hot loop's logging behind one level comparison made before the loop.
