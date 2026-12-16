---
name: find-needle
description: >
  Hunt down a needle: a file you wrote but cannot locate, anywhere across your
  projects, from a half-remembered name or topic. Use when the location is
  recalled rather than known, such as a skill or plan or note you were writing
  some time ago, when a remembered path, directory or project turns out not to
  exist, and when the question is whether something was ever run, deployed or
  last touched rather than only where it is. For searching inside a repository
  you are already working in, Grep and Glob are cheaper and better.
metadata:
  argument-hint: "what you remember about the needle; add 'no stops' to skip the guess"
---

# Find Needle

Recall is the adversary. You remember *what you called it* far better than
*where you put it*, and the two fail differently: a wrong name still ranks near
the top of a keyword search, while a wrong location removes the needle from the
haystack entirely and no keyword can bring it back. The flow below is ordered by
that asymmetry.

The second adversary is the empty result. "I searched and found nothing" is a
claim about the world; "I searched these surfaces and found nothing" is a claim
about the search. Only the second is true, and everything here exists to make
the first unprintable.

The vocabulary, needle, haystack, surface, verdict and register, is defined in
[words](references/words.md); read it once before the first hunt. Two rules
travel with it. A verdict is `FOUND`, `PROVEN` or `NOT PROVEN`.
There is no fourth. A claim is never printed above the register that produced it.

Everything runs through `hunt.bash`, which keeps the audit trail: a probe run
any other way did not happen as far as the verdict is concerned, and
`hunt.bash list` and `hunt.bash show` read any earlier hunt back, run by run.
Step 0 is the one command outside it, and is allowed out precisely because it
records no run and marks nothing searched. The trail is the product: a hunt that
sees the needle in its first run still records every step. Set `SCRIPTS_DIR` to
the `scripts` directory under the base directory the harness printed when it
loaded this skill, in every block, since each tool call is a fresh shell. Read
`hunt.bash --help` and each `probe-*.bash --help` for flags rather than guessing.

## The flow

### 0. The guess, before any ceremony

```sh
"${SCRIPTS_DIR}/find-needle.bash" --near "${ONE}" --near "${ANOTHER}" "${WORD}"
```

The command you would have typed anyway, priced at one probe. It is possible
when a literal word exists to type, the filesystem alone answers the question,
and the question is where something is. Repeat `--near` when the needle could be
in any of several places: widen `--root` to cover them and let the hints rank,
since one raises a directory without excluding anywhere else, and a hint naming
nothing is dropped with a warning rather than applied in silence.

**Print it and stop.** Whoever asked often knows the answer the moment they see
the command, and their correction beats the run it replaces. Run without waiting
only when the request named the process, `no stops` or the whole flow: wanting
help is the ordinary case, and is exactly what stopping serves.

This is not a search, it is a bet: it bounds nothing, so nothing may be
concluded from its failure, which is what lets it be narrow where step 3 may
not. Either outcome is worth keeping, and `hunt adopt --found` or `--refuted`
records it as a hypothesis while marking no surface searched. The precondition,
the routing, and the seam are in [step zero](references/step-zero.md).

**Done when** the command has been printed and answered, or skipped with the
failed check named. An adopted hunt carries on at step 1.

### 1. The gate

```sh
HUNT=$("${SCRIPTS_DIR}/hunt.bash" new --type location --question "${QUESTION}" --needle "${WORD}")
"${SCRIPTS_DIR}/hunt.bash" gate --hunt "${HUNT}" --location-default
```

The gate freezes the surfaces this hunt may reach, before any is searched. It
is mandatory, because `NOT PROVEN` is available to a location hunt too and
needs a list to print; enumerating surfaces after searching is how an unbounded
negative gets written down.

The default reaches the filesystem alone. Add `--with git` when "I wrote it" is
what separates the needle from copies you did not: `git` is the only surface
that can testify to authorship, and the gate is where that bound is stated.
`--needle` takes a bare name word: reduce a remembered glob such as `gcp-*.md`
to its literal fragment, and hold topic words back for step 4.

**Done when** the frozen list exists, and for a predicate hunt every surface it
requires is listed with every `service:` one unreachable and reasoned.

### 2. Probe the name, before reading any content

```sh
"${SCRIPTS_DIR}/hunt.bash" run names --hunt "${HUNT}" --root "${ROOT}" --needle "${WORD}" --needle "${OTHER}"
```

A needle remembered by name is a fact about a path before it is a fact about
content, so the first pass reads no files. It walks all of `--root` and ignores
`--dir` and `--path`, since a narrowing is likeliest to be wrong: root it where
the requester said, or at a found hit's parent to see its neighbours, and at
home (the default) only when the place is unknown. Pass two or three spellings
and rank by how many match; with one, read the distribution under the table and
the footer, which says whether it was cut. Caches and vendored trees under home
are dropped by default; `--no-default-excludes` walks them too.

**Done when** the top rows and the distribution have been read. A `dir` row
shallow in the tree is the strongest possible hit.

### 3. Test every location claim, from both sources

Whoever asked, including yourself an hour ago, supplied the haystack from
memory. Check that each stated root exists and could hold the needle, then
declare the haystack you are about to search:

```sh
"${SCRIPTS_DIR}/hunt.bash" declare --hunt "${HUNT}" --root "${ROOT}" --dir .local --ext md
```

Two failures, and the second is the expensive one. A stated **root** that does
not exist is cheap to catch and silently shrinks the haystack to nothing. A
stated **constraint** that excludes the needle errors nowhere: every later pass
runs clean, finds nothing, and the constraint is never suspected. A constraint
you cannot check is a constraint to drop. Before declaring, check whether any
top row from step 2 falls outside a constraint you are about to state: if one
does, widen or drop that constraint.

The declaration supplies every later content run's flags (a names run takes
only its own `--root`); one passed to `hunt run` replaces it, journaled as a
fork. `--exclude-nested-repos` drops each repository cloned below the root, a
constraint to state only if you wrote nothing in one.

**Done when** every root and constraint is confirmed or dropped, and the
searcher's own haystack is declared. Say which ones you dropped.

### 4. Rank by combination, not by repetition

```sh
"${SCRIPTS_DIR}/hunt.bash" run content --hunt "${HUNT}" --needle "${WORD}" --min 2
```

Content ranking scores a file by how many **distinct** keywords it matches, so
the keywords must be independent facts, not synonyms of one fact. Three words
that would co-occur only in the needle beat ten about the same idea: what it
does, what it was for, a tool it names, a proper noun in it. Then raise `--min`
toward the keyword count to demand the combination rather than any one hit.
Files tied on score share a rank: a tie block is one row, not a ranking. Outside
a hunt this probe defaults to `--dir .local`: step 3's trap, in this skill's hands.

**Done when** a hit is confirmed, or the top rows are all explicable as
something else, which sends you to step 5 rather than to more keywords.

### 5. Widen one axis at a time

More keywords cannot fix a haystack that excludes the needle. Widen instead,
one axis per run, so you learn which axis was wrong.

| Axis | Move |
| --- | --- |
| Location | Drop `--dir`, or `--all` for the whole root |
| Type | Add `--ext`, or `--any-ext` for every type at once |
| Strictness | Lower `--min` back toward 1 |
| Age | Bound the window with `--newer` and `--older` if you recall roughly when |

`hunt run` journals each departure from the declaration as a fork. A narrowing
you apply by reading is a `--kind filter` note against the run it narrows:
`"${SCRIPTS_DIR}/hunt.bash" note --hunt "${HUNT}" --kind filter --run 003 "dropped the vendored rows"`.

**Done when** an axis change produced the needle, or all four are at their
widest and the needle may not be a file any more: see
[recovery](references/recovery.md).

### 6. Confirm, or bound

A plausible hit is not the needle. Open it, check the thing you actually
remember, then say what was wrong about the original description: that is the
part worth keeping. When the memory is a topic rather than a fact, read the
title and first section, then grep for two words the description implies but
never used. When the needle is a set, pass every path. Where the files may hold
credentials or personal data, confirm from names, sizes and a header instead.

```sh
"${SCRIPTS_DIR}/hunt.bash" confirm --hunt "${HUNT}" "${PATH_FROM_THE_TABLE}" \
    --correction "it was never under notes/"
"${SCRIPTS_DIR}/hunt.bash" verdict --hunt "${HUNT}"
```

**Done when** `FOUND` is printed with the corrections, or `NOT PROVEN` with the
frozen list. The verdict refuses while a surface is pending, names the run that
clears it, and holds the filesystem pending until `--all --any-ext` swept home.

### 7. The predicate phase, only when a second question was asked

```sh
PREDICATE=$("${SCRIPTS_DIR}/hunt.bash" new --type predicate --predicate executed \
    --question "was it ever run" --needle "${WORD}" --from-hunt "${HUNT}")
"${SCRIPTS_DIR}/hunt.bash" gate --hunt "${PREDICATE}" --surface ...   # every one it needs
```

A location hunt ends at step 6 and goes to step 8. A second question about a
found needle, was it run or when was it last touched, is its own hunt, gated as
[surfaces](references/surfaces.md) sets out. `PROVEN` needs an `event`, or an
`inference` of high confidence, naming the confirmed path.

**Done when** `PROVEN` is printed with its evidence, or `NOT PROVEN` with its
bounds.

### 8. Compose

```sh
"${SCRIPTS_DIR}/hunt.bash" dream --hunt "${HUNT}" <"${STORY}"
"${SCRIPTS_DIR}/hunt.bash" hypothesis --hunt "${HUNT}" --claim "${CLAIM}" --test "${FALSIFICATION}"
"${SCRIPTS_DIR}/hunt.bash" hypothesis --hunt "${HUNT}" --claim "${CLAIM}" --status refuted
"${SCRIPTS_DIR}/hunt.bash" report --hunt "${HUNT}"
```

The test that would kill a hypothesis is there to be run. Run each one that is
cheap through `hunt run` where a probe exists, as a `manual-search` note where
none does, and record the outcome by recording the claim again with its status.

**Done when** the report exists and every hypothesis is `refuted`, `confirmed`,
or `open` with the reason it went untested. Print the verdict line inline for
whoever asked, and offer the path of `report.md` rather than pasting it.
