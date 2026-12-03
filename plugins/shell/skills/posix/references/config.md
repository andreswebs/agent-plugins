# Configuration Paths

**Trigger:** the script has a path a caller or test must redirect.

A path the script always owns can stay a `readonly` constant. Give a redirectable path an environment override over an XDG default. The minimal form is one line at the top of the file:

```sh
MYTOOL_CONFIG_FILE="${MYTOOL_CONFIG_FILE:-${XDG_CONFIG_HOME:-${HOME}/.config}/mytool/config}"
```

This is what makes the script testable: a test points the variable at a directory under `/tmp` instead of patching the script.

## Accessor Form

For anything sourced, or with more than one path, use one accessor per path. Replace the `MYTOOL_` prefix with the project's own.

```sh
mytool_get_config_home() {
    _mytool_get_config_home_dir="${MYTOOL_CONFIG_HOME:-${XDG_CONFIG_HOME:-${HOME}/.config}/mytool}"

    case "${_mytool_get_config_home_dir}" in
    /*) ;;
    *)
        echo_stderr "config home must be an absolute path: ${_mytool_get_config_home_dir}"
        return 1
        ;;
    esac

    printf '%s\n' "${_mytool_get_config_home_dir}"
}

mytool_get_config_location() {
    _mytool_get_config_location_home=$(mytool_get_config_home) || return 1
    printf '%s\n' "${MYTOOL_CONFIG_FILE:-${_mytool_get_config_location_home}/config}"
}
```

A caller captures and checks the result like any other fallible call:

```sh
if ! _mytool_load_file=$(mytool_get_config_location); then
    return 1
fi
```

These accessors run before the files exist, on a first run or in a test that has created nothing yet. The Floor's `path_resolve` needs the parent directory to exist, so it cannot canonicalise such a path; the accessor requires an absolute path instead, and the code that creates the directory resolves it afterwards.

Data files go under `${XDG_DATA_HOME:-${HOME}/.local/share}` and cache under `${XDG_CACHE_HOME:-${HOME}/.cache}`, handled the same way.

Accessors rather than bare variables mean the override is honoured at every call site, including from a sourced library that never saw the top-level assignments.

## Reading a Configuration File

There is no JSON or YAML reader in POSIX. A script that owns its configuration format keeps it to `key=value` lines, read without `eval` and without sourcing the file, either of which would execute whatever the file contains:

```sh
mytool_config_get() {
    _mytool_config_get_file=$(mytool_get_config_location) || return 1

    while IFS='=' read -r _mytool_config_get_key _mytool_config_get_value; do
        if [ "${_mytool_config_get_key}" = "${1}" ]; then
            printf '%s\n' "${_mytool_config_get_value}"
            return 0
        fi
    done <"${_mytool_config_get_file}"

    return 1
}
```

With two variables, `read` puts everything after the first `=` into the second, so a value may itself contain `=`. A configuration that must be JSON fires `json` and `deps`.

## Passing Configuration to Subprocesses

A child process inherits exported variables and nothing else. There is no `export -f`: both baseline shells reject it. A function needed by a child lives in a file the child sources, and the parent passes that file's path.

Assign, then export, when the value comes from a command:

```sh
MYTOOL_CONFIG_HOME=$(mytool_get_config_home) || return 1
export MYTOOL_CONFIG_HOME
```

Exported variables are global state: prefer arguments where a plain argument will do.
