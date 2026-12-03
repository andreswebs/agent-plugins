# Utilities and Dependencies

The shell language is half of portability. The other half is the commands the script calls: dash on Debian runs GNU coreutils, busybox ash runs busybox applets, and a BSD or macOS `/bin/sh` runs a third set. The rule is the same as for the language: POSIX-specified utilities, with POSIX-specified options.

In practice that means short options only. GNU long flags such as `--recursive` are an extension, and busybox implements only some of them.

## Replacements

Common commands and options that are not in POSIX.1-2018, each with what to write instead:

| Not POSIX                   | Write instead                                                                 |
| --------------------------- | ----------------------------------------------------------------------------- |
| `mktemp`, `mktemp -d`       | `mkdir -m 700` on a path under `${TMPDIR:-/tmp}`; see `references/signals.md` |
| `realpath`                  | `cd` and `pwd -P` on the directory part; `path_resolve` in the Floor          |
| `readlink`                  | `ls -l` and strip up to `->`, or avoid needing the target                     |
| `which`, `type`             | `command -v`                                                                  |
| `seq 1 5`                   | a `while` loop on `$((i + 1))`                                                |
| `sed -i`                    | write to a new file beside the target, then `mv` it over                      |
| `grep -o`                   | `sed -n 's/.*\(pattern\).*/\1/p'`                                             |
| `grep -P`                   | `grep -E` with POSIX character classes                                        |
| `grep -r`                   | `find dir -type f -exec grep -l pattern {} +`                                 |
| `head -c N`                 | `dd bs=1 count=N 2>/dev/null`                                                 |
| `tac`                       | `sed '1!G;h;$!d'`                                                             |
| `stat`                      | `ls -l` fields, `find -newer`, or `wc -c <file` for size                      |
| `date -d`, `date +%s`       | `date -u '+%Y-%m-%dT%H:%M:%SZ'`; date arithmetic in `awk` if unavoidable      |
| `find -print0`, `xargs -0`  | `find ... -exec cmd {} +`                                                     |
| `find -maxdepth`, `-delete` | `-prune`, `-exec rm -f {} +`                                                  |
| `sort -V`, `sort -h`        | `sort -n` on a normalised key                                                 |
| `sha256sum`, `md5sum`       | `cksum`, which is a CRC and not a security hash; a real digest fires `deps`   |
| `tar`                       | not in POSIX, and `pax` is absent in practice; treat `tar` as a dependency    |
| `cp -a`                     | `cp -R -p`                                                                    |
| `ln -r`, `ln -T`            | compute the relative target yourself                                          |
| `timeout`                   | a background `sleep` and `kill`; fires `signals`                              |
| `nproc`                     | `getconf _NPROCESSORS_ONLN`, itself an extension, so probe it                 |

Writing a file in place without `sed -i`, safely:

```sh
_rewrite_new="${target}.new.${$}"
if ! sed 's/old/new/' "${target}" >"${_rewrite_new}"; then
    rm -f "${_rewrite_new}"
    return 1
fi
mv "${_rewrite_new}" "${target}"
```

The new file sits beside the target so the `mv` stays on one filesystem and replaces it atomically.

## Specified but Missing

Being in POSIX does not put a utility on the machine. Observed on the baseline images:

| Utility      | `debian:stable-slim` | `busybox:stable` |
| ------------ | -------------------- | ---------------- |
| `pax`        | missing              | missing          |
| `bc`         | missing              | present          |
| `join`       | present              | missing          |
| `ed`         | missing              | present          |
| `patch`      | missing              | present          |
| `m4`, `file` | missing              | missing          |
| `tput`       | present              | missing          |

`awk`, `sed`, `grep`, `tr`, `cut`, `sort`, `uniq`, `wc`, `find`, `xargs`, `od`, `cksum`, `cmp`, `diff`, `comm`, `paste`, `expr`, `tee`, `date`, `id`, `basename`, `dirname` and `env` are present on both. Use `awk` for arithmetic beyond integers rather than `bc`. Anything in the missing column is treated as a dependency, exactly as if it were not in POSIX.

## The `deps` Tag

**Trigger:** the script calls a command POSIX does not specify, a specified one from the table above, or an option outside the specification.

Some scripts exist to drive `git`, `curl`, `jq` or `docker`, and no POSIX replacement applies. Such a command is a declared dependency: probed before any real work, every missing one reported in a single pass.

```sh
mytool_check_dependencies() {
    _mytool_check_dependencies_missing=''

    for _mytool_check_dependencies_cmd in curl jq tar; do
        command -v "${_mytool_check_dependencies_cmd}" >/dev/null 2>&1 ||
            _mytool_check_dependencies_missing="${_mytool_check_dependencies_missing} ${_mytool_check_dependencies_cmd}"
    done

    if [ -n "${_mytool_check_dependencies_missing}" ]; then
        echo_stderr "missing required commands:${_mytool_check_dependencies_missing}"
        return 1
    fi
}
```

A command being present says nothing about its options, and with a dependency the options differ by implementation: busybox `wget`, `tar` and `sed` each accept a subset of what the GNU builds do. The same goes for an option outside POSIX.1-2018 on a specified utility, such as `sed -E`, which entered the specification only in 2024. Where the script needs a specific option, probe the behaviour rather than the name, on a harmless input:

```sh
if ! printf 'a\n' | sed -E 's/(a)/\1/' >/dev/null 2>&1; then
    echo_stderr "sed with -E is required"
    return 1
fi
```

Scale the check to the need: one dependency owes one `command -v` line, not the function above.

A dependency is also what the baseline containers lack. `scripts/verify.sh` runs with the stock images, so a test that needs `jq` either supplies a stub on `PATH` or the run sets `POSIX_VERIFY_DASH_IMAGE` and `POSIX_VERIFY_ASH_IMAGE` to images that carry it.
