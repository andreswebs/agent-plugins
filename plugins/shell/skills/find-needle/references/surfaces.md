# Surfaces

A surface is a place that can testify. The vocabulary is fixed so that the gate
can validate a list, and a name outside it is refused rather than accepted as a
free-text note.

| Surface | Probe | Notes |
| --- | --- | --- |
| `filesystem` | `probe-names`, `probe-content`, `probe-stat`, `probe-witness` | Four probes, four different questions about the same surface |
| `shell-history` | `probe-shell` | zsh and bash. Not atuin or fzf in this version |
| `transcript` | `probe-transcript` | Claude Code sessions and subagents. Other harnesses are not searched |
| `git` | `probe-git` | Every ref, not the current branch |
| `editor-history` | none | Searched by hand, recorded with a note |
| `backup` | none | Searched by hand, recorded with a note |
| `service:<name>` | none, ever | May only be declared unreachable |

The contract admits new probes without changing `hunt`: any executable that
accepts `--surface` and `--needle`, emits JSONL with one `haystack` record, and
exits 0, 1 or 2 as the contract says, can be run through `hunt run`. That is
how atuin, another harness's transcripts, or a backup volume would arrive.

## The gate

The frozen list is data, not prose. Nothing marks a surface from a flag you
pass: only a recorded probe exit code, or a `manual-search` note, may change a
disposition.

```sh
scripts/hunt.bash gate --hunt "${PREDICATE}" \
    --surface filesystem:reachable \
    --surface shell-history:reachable \
    --surface transcript:reachable \
    --surface "service:modal:unreachable:remote control plane, not queried by design" \
    --surface "git:unreachable:never committed" \
    --surface "editor-history:unreachable:no probe in this version" \
    --surface "backup:unreachable:not asked"
```

A reachable entry needs a probe, or the plan `manual` written as
`--surface editor-history:reachable:manual`. An unreachable entry needs a
reason. `--location-default` expands to `filesystem` reachable and the other
five unreachable with the reason `location hunt`; `--with NAME`, repeatable,
opts one of the five back in, with its probe where it has one and by hand
where it does not. `--with git` is the usual case: a needle is something you
wrote, and `git` is the only surface that can testify to authorship.

Refused: a name outside the vocabulary, a catch-all such as `other` or
`everything`, a reachable `service:` entry, a reachable probeless surface with
no plan, an unreachable entry with no reason, a duplicate name, an empty list,
and a second gate on the same hunt. The predicate gate additionally refuses a
list that fails to name every surface the predicate needs, and, for
`executed`, one that names no `service:` surface at all.

## Dispositions

`pending`, `searched`, `unreachable`. A probe exiting 0 or 1 marks the surface
`searched`: the difference between them is whether anything was there, which is
a finding, not a disposition. Exit 2 marks it `unreachable` and copies the
probe's own reason into the list. Any other exit leaves it `pending` and says
so, because a crashed probe recorded as "searched, nothing found" is the
original defect wearing a new coat.

## Searching a surface by hand

`editor-history` and `backup` have no probe in this version. Freeze them
reachable with plan `manual`, search them, then record it:

```sh
scripts/hunt.bash note --hunt "${HUNT}" --kind manual-search --surface editor-history \
    "searched Code/User/History and Cursor local history for the stem"
```

That is the only journal entry that changes state. It is refused for a surface
that has a probe, for one not on the frozen list, and for one frozen
unreachable: a note that turned an unreachable surface into a searched one
would let the hunt claim a pass over ground the gate said it could not reach.
A narrowing applied to a probed surface by reading its run is a different
thing and has its own kind: `--kind filter --run NNN`, which may name the
surface and changes nothing.

## Orienteering

Before reading what a surface holds, read what it can testify to at all.
`probe-shell` and `probe-transcript` emit an `orienteering` record for each
file or store they touch, and it is printed first.

```text
what zsh can testify to:
  file: ~/.zsh_history
  path_from: default
  lines: 15160
  timestamped_lines: 1422
  first_timestamped_line: 11763
  oldest_ts: 2026-08-26T13:47:55Z
  newest_ts: 2026-09-03T16:18:31Z
  continuation_lines: 3737
  sh_resolves_to: /bin/bash
```

Read that as a finding, not as preamble. This file goes back eight days in its
dated half, so "was this ever run" is answerable for eight days and undated
before that. A history probe that cannot say so produces exactly the false
negative the skill exists to prevent. `path_from` says whether the path came
from a flag, the environment or a default, which matters because `HISTFILE` in
the probe's environment belongs to whatever launched the agent.

An `exists: false` record is the difference between an unreachable surface and
an empty one, and it is why "no history file" never reads as "no such command".

## Witnesses

A witness is an artifact that exists only as a side effect of an action and
carries no name linking it to that action, so no name or keyword search
reaches it: a `__pycache__` entry is a witness to an import. `probe-witness` matches
`scripts/witnesses.tsv` around a located needle and emits register 2
inferences. Four tab-separated columns: `glob`, `action`, `confidence`,
`notes`, where `notes` says what the witness is and why it implies the action.

Three glob forms:

- a plain glob, relative to the needle's directory, or to the home directory
  when it starts with a tilde
- `contains:<glob>`, for a file that must exist **and** mention the needle's
  path, which is how an editor's workspace record is read
- `xattr:<name>`, for an extended attribute on the needle itself

`{stem}` and `{name}` are filled from the needle before expansion; `{group}` is
the text matched by the first `*`, and `{mtime}` the witness's modification
time. A home-relative row fires only when it is already specific to the needle,
either through `{stem}` or `{name}` or because the tool it is about is named in
the needle's own path. Without that rule every service this machine has ever
been logged into would be offered as an inference about an unrelated file.

To extend the table, add rows to
`${XDG_CONFIG_HOME:-~/.config}/find-needle/witnesses.tsv`, which is appended to
the bundled one, or pass `--table PATH`. Every inference cites the file and line
it came from, so a surprising one can be read at its source.

No witness action may claim that a remote system received anything. A token in
`~/.modal.toml` proves authentication happened on this machine; it says nothing
about a deploy, and the wording says so.

## Noise on the filesystem surface

The probes prune dependency trees, language caches and editor-managed
directories, because a hit inside one is a copy of something that also exists
in a project and can never be the needle. That pruning is what makes a name
search over a whole home directory usable at all.

A repository cloned below the root is vendored whole, and it is the dominant
noise in a tree of client work: `--exclude-nested-repos` on `probe-names` and
`probe-content` drops every directory holding a `.git` entry other than the
root itself, and `hunt declare` carries the flag into every run. Residual noise
is a signal to raise `--min`, not to add prunes on the command line. Persistent per-machine noise belongs in the ignore file the probes read
on every run; `--help` names its location and precedence. A `.needleignore`
inside a searched directory covers noise local to one project, and
`--no-ignore-file` turns the discovered ones off for one run.
