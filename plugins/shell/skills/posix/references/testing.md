# Testing

**Trigger:** the file is sourced by other code, or holds logic worth isolating from its side effects.

A test exists to produce evidence the script behaves as claimed on the paths that matter, above all the failure paths, and on both baseline shells. Reading the code is not evidence, and neither is a run under the developer's own `/bin/sh`.

Tests are plain POSIX sh files, held to the same Floor as the code they test, with no framework to install into a container. `scripts/verify.sh` executes every file named `*_test.sh` under dash and busybox ash.

Everything not worth isolating is verified by invoking it with `verify.sh -r`, once per failure path: unknown option, missing required argument, unreadable or absent input, the external command failing. The reported `status=` is the evidence; check it is the status intended, not only that the two shells agree.

For a thin wrapper over an external CLI such as `git` or `curl`, do not stub that CLI to manufacture a suite: you would be testing the stub. If logic inside the wrapper becomes worth testing on its own, move it into a function and test the function.

## Layout

```text
mytool.sh
test/
├── assert.sh               # copied from this skill's assets/assert.sh
├── fixtures/               # test data
├── text_trim_test.sh       # one file per function under test
└── cli_test.sh             # the script as a user drives it
```

Copy `assets/assert.sh` from this skill's directory into `test/`. It is small enough to read in full and belongs to the project once copied.

Tests run from the project root, so every path in a test is relative to it.

## A Test File

```sh
#!/bin/sh

set -o nounset

. ./test/assert.sh

MYTOOL_SOURCED=1
. ./mytool.sh
set +o errexit

TEST_DIR="${TMPDIR:-/tmp}/text_trim_test.${$}"
mkdir -m 700 "${TEST_DIR}" || exit 1
trap 'rm -rf "${TEST_DIR}"' EXIT

assert_equal 'a b' "$(text_trim '  a b  ')" 'text_trim: strips both ends'
assert_equal 'a b' "$(printf '  a b \n' | text_trim)" 'text_trim: reads stdin'
assert_equal 'C:\new' "$(text_trim 'C:\new')" 'text_trim: keeps backslashes'

: >"${TEST_DIR}/file"
ln -s "${TEST_DIR}/missing" "${TEST_DIR}/broken"
assert_success 'is_readable_file: existing file' is_readable_file "${TEST_DIR}/file"
assert_failure 'is_readable_file: broken symlink' is_readable_file "${TEST_DIR}/broken"

assert_status 1 'main: unknown option exits 1' main --bogus

test_summary
```

What each part is for:

- **`MYTOOL_SOURCED=1` before the `.`** is the Floor's guard variable: the functions load and `main` does not run.
- **`set +o errexit` after the `.`** undoes the strict mode the script set at file scope when it was sourced. A test file runs without `errexit`, since a failing command is what it is there to observe.
- **The scratch directory is under `/tmp`.** `verify.sh` mounts the project read-only, so a test that writes into the project tree fails there. A test that needs fixtures copies them into `TEST_DIR` first.
- **`test_summary` is the last command**, so its status is the file's: non-zero when any assertion failed.

Sourcing follows `. ./path`, with the slash; shellcheck follows the same paths because `verify.sh` passes `--external-sources`.

## The Assertions

| Function                                 | Passes when                       |
| ---------------------------------------- | --------------------------------- |
| `assert_equal EXPECTED ACTUAL LABEL`     | the two strings are identical     |
| `assert_status N LABEL COMMAND [ARG...]` | the command exits with status `N` |
| `assert_success LABEL COMMAND [ARG...]`  | the command exits 0               |
| `assert_failure LABEL COMMAND [ARG...]`  | the command exits non-zero        |

The status assertions run the command in a subshell with its output discarded, so an `exit` inside the code under test, as in `main --bogus`, ends the subshell and not the test file. For the same reason a function that sets result variables is called directly and its variables compared with `assert_equal` afterwards.

To assert on output and status together, capture first:

```sh
_test_status=0
_test_output=$(mytool_get_config_home 2>/dev/null) || _test_status="${?}"
assert_equal 0 "${_test_status}" 'mytool_get_config_home: succeeds'
assert_equal "${HOME}/.config/mytool" "${_test_output}" 'mytool_get_config_home: default'
```

Never read a status through a pipe. There is no `PIPESTATUS`, so `./mytool.sh --bad 2>&1 | tail -2` reports the status of `tail`, and a check that always passes is worse than no check.

## Adversarial Cases

Every function that takes a path, a name, or a number gets a case per failure mode: missing arguments, empty strings, unreadable or absent files, broken symlinks, and input that looks like shell syntax. Drive them from a quoted heredoc, one case per line:

```sh
while IFS= read -r unsafe; do
    assert_failure "is_readable_file: rejects ${unsafe}" is_readable_file "${unsafe}"
    assert_failure "is_unsigned_integer: rejects ${unsafe}" is_unsigned_integer "${unsafe}"
done <<'EOF'
$(touch /tmp/pwned)
`touch /tmp/pwned`
; touch /tmp/pwned
*
-n
EOF
assert_failure 'adversarial input was never executed' test -e /tmp/pwned
```

The quoted delimiter keeps the shell from expanding the cases while reading them. The final assertion is the one that matters: rejecting the input is not enough if it ran on the way.

Include a value with a backslash sequence such as `C:\new` wherever text passes through the code. It is the case that separates the two shells when an `echo` has slipped in.

## Running

From the project root, with the script and every test file:

```sh
sh "${SKILL_DIR}/scripts/verify.sh" mytool.sh test/assert.sh test/text_trim_test.sh test/cli_test.sh
```

A `FAIL` line for a test is followed on stderr by that file's output, in which each failed assertion is a `not ok` line with the expected and actual values. A test that passes on one shell and fails on the other has found exactly what this skill exists to find: fix the script, not the test.
