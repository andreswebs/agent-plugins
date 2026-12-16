# Worktree Runs

Run a QA plan against a disposable git worktree, so testers never touch the
real checkout and every run starts from the same commit.

## Choose the tool

Check for the Worktrunk CLI with `whence -p wt` (zsh) or `type -P wt` (bash).

- **Found:** use `wt` as below. It runs the project's pre-start hooks and
  copies ignored files listed in `.worktreeinclude`, so the copy matches a
  working checkout.
- **Not found:** use `git worktree add --detach "${COPY}" "${SHA}"` and
  `git worktree remove --force "${COPY}"`. The copy then has tracked files only:
  no hook output, no ignored files. State that in the plan's preconditions.

Call the binary as `command wt`. In an interactive shell `wt` is often a shell
function wrapping the binary so `wt switch` can change directory; agent shells
want the binary.

## Know what the copy contains

A path in `.worktreeinclude` reaches the copy only when it is also gitignored.
Check each entry on the path itself with `git check-ignore -v "${ENTRY}"`, which
also reports `.git/info/exclude` and global excludes. Confirm each entry exists
in the real repository before the plan lists it as present.

Ignored files copied in carry the same access rules as the originals: a path
the agent must not read in the real repository is equally off limits in the
copy, including to recursive searches rooted at the copy.

## Place the copy outside the repository

Set the location per call with an absolute path under the run directory:

```sh
--config-set "worktree-path = \"${COPY}\""
```

A worktree directory inside the repository is usually ignored only by global
excludes, and tools that walk the tree without reading them (indexers, graph or
doc builders, linters) pick the copy up. Use absolute paths for any tool output
written outside the repository.

## Lifecycle

Base every copy on a pinned commit SHA, never `@` or a branch name, so resets
reproduce the same state. Name run branches under one prefix (for example
`qa/`) so teardown can find them.

```sh
fresh_copy() {
  command wt -C "${REPO}" remove "${BRANCH}" --force -D --foreground -y 2>/dev/null
  command wt -C "${REPO}" switch --create "${BRANCH}" --base "${SHA}" \
    --no-cd -y --format json \
    --config-set "worktree-path = \"${COPY}\"" || return 1
  [[ "$(git -C "${COPY}" rev-parse HEAD)" == "${SHA}" ]]
}

drop_copy() {
  command wt -C "${REPO}" remove "${BRANCH}" --force -D --foreground -y
}
```

Flags that matter:

| Flag | Why |
| --- | --- |
| `-y` | No prompts in an unattended run |
| `--no-cd` | Leaves the calling shell where it is |
| `--force` | The copy is always dirty after testing |
| `-D` | The run branch is never merged; without it the worktree goes and the branch stays |
| `--foreground` | Removal finishes before the next create starts |

`fresh_copy` doubles as the reset between test cases: it removes any existing
copy and recreates it at the pinned SHA.

## Teardown check

The run is clean when all three hold in the real repository:

- `git worktree list` shows only the main worktree
- `git branch --list 'qa/*'` prints nothing
- `git status --porcelain` prints nothing
