# Step zero

The guess, and the seam that turns its outcome into a record.

## Why a guess is allowed to be narrow

The rest of the flow moves name before content and wide before narrow, and step
2 refuses a narrowing outright, because a stated constraint that excludes the
needle errors nowhere. Step zero inverts all of that, and is still safe, for one
reason: **nothing may be concluded from its failure.**

It is not a search, it is a bet. A search claims ground. A bet claims only that
one place was worth trying first. So the ordering rule is untouched: it governs
searching, and step zero exists to find out whether searching is needed at all.

That is also why a hit needs no exhausted surface list. `FOUND` rests on a path
you can open and read; only `NOT PROVEN` needs bounds, and a guess never prints
one.

## The precondition

All three must hold, and all three are answerable from the question alone,
before touching the disk:

1. **A literal word exists.** Something you would actually type: a name
   fragment, a proper noun, a tool named in the file. A purely topical memory,
   "that note about the diagram thing", has nothing to put on a command line.
2. **The filesystem alone answers it.** A question turning on who wrote it,
   whether you ran it, or what you said about it needs a surface the one-liner
   cannot reach.
3. **It asks where something is.** "Where is it" fits on one line. "Was it ever
   deployed" does not, at any length.

## Failure routes the hunt

A precondition that fails is not a dead end, it classifies the hunt, and the
check that failed says where to go:

| Failed check | What it means | Go to |
| --- | --- | --- |
| No literal word | a combination problem, not a name problem | step 4, spending the effort on independent keywords |
| Needs another surface | authorship or execution is the real question | step 1, gating `--with git` or the surfaces the question needs |
| Not a location question | it was a predicate all along | step 7 |

Name the check that failed when skipping, so the skip is a decision on the
record rather than an omission.

## Blocking

Print the command and stop there.

The person who asked is often the fastest search engine in the room: they read
the command, recognise the directory, and correct the hint before a probe runs.
That correction is worth more than the run it replaces.

Stop by ending the turn with the command printed, rather than by offering a
choice. The most valuable answer at that moment is a correction in free text,
and a menu would narrow exactly the response worth waiting for.

Run it without waiting only when the request named **the process itself**:
`no stops`, the whole flow, the audit trail. That is the key, and it is
narrower than it first looks. Eagerness is not the trigger, and neither is a
request for help: "help me find this" is the ordinary case, and stopping is
what serves it. The exception fires when someone wants the protocol run, not
when they want an answer quickly.

A request that says to run the guess, "run the first guess, then ask me", is a
third case: run that one probe, print its table, and stop there, as if it had
been printed and answered with "go".

`no stops` is the token the skill's `argument-hint` advertises, so it is the
one phrasing a requester can be expected to know. Treat any plain equivalent
the same way.

When it does fire, print the command, run it, and carry the outcome into the
flow: someone asking for the whole protocol usually wants the audit trail, not
a claim that the location is unknown, and a lucky hit still becomes a recorded
`FOUND` through the seam below.

## The hint

`--near DIR` raises files under a directory without excluding anything outside
it. A correct hunch floats the needle to the top exactly as `--dir` would; a
wrong one costs a noisier table and nothing else, because the needle is still
in it, lower down.

The boost is worth less than one distinct needle, so a hunch can reorder files
the words matched equally well but can never invent a match the words did not
support. It applies only to files already matched, so it never adds a row.

The hint ranks content matches only. With `--names`, which binaries such as a
deck or a spreadsheet need because their content cannot be read, `--near` and
`--all` are ignored with a warning; aim that guess with `--root` instead, set to
the place the hint would have named.

Use `--dir` or `--path` when you genuinely mean to narrow the haystack, and
`--near` when you mean "probably here". Confusing the two is how a wrong hunch
becomes a silent exclusion.

### Several places at once

A recall is rarely one directory. "It is in one of these three projects" is the
ordinary shape, and it has a counter-intuitive answer: **widen the root to cover
all of them, and pass one `--near` per candidate.**

```sh
"${SCRIPTS_DIR}/find-needle.bash" --root ~ --dir .local --ext md \
    --near "${FIRST}" --near "${SECOND}" --near "${THIRD}" "${WORD}"
```

The flag is repeatable, and several hints express a distribution over locations
rather than a single bet. Every candidate is ranked up, none of them excludes
the others, and a fourth place nobody thought of still appears in the table,
lower down. Choosing one root and hoping is the move this replaces: it is the
same guess with the failure mode added back.

A hint that names nothing is dropped with a warning rather than applied, so
candidates need no checking before they are offered. That is `--near` doing what
`--dir` cannot: being wrong about one place costs a row of noise instead of
removing the needle from the haystack.

## The seam

```sh
"${SCRIPTS_DIR}/hunt.bash" adopt --found "${PATH_FROM_THE_TABLE}" \
    --needle "${WORD}" --question "${QUESTION}"
"${SCRIPTS_DIR}/hunt.bash" adopt --refuted "not under ${LIKELY_DIR} as md" \
    --needle "${WORD}" --question "${QUESTION}"
```

`hunt adopt` creates the hunt with the guess already recorded, as a hypothesis
carrying its status and the test that would overturn it, plus a journal
observation naming the ground it covered.

It records **no run** and marks **no surface searched**. A probe run outside
`hunt.bash` still did not happen as far as the verdict is concerned, and it
should not: a narrow guess is not a pass over the filesystem, and letting one
count as a pass is how a hunt would reach `NOT PROVEN` without the search the
gate was drawn for. What the guess produced is a prior that was tested, and a
hypothesis is the right home for that.

An adopted hunt is an ordinary hunt. It still gates, and continues from step 1.

The refuted claim is the part worth having. A location prior known to be false
is durable knowledge, and it is what stops the same wrong directory being
guessed again next month.

A confirmed path is the other part worth having, and its value is realised by
the next hunt, not this one. A sibling search starts from the directory that
held the last find, and an adopted hit is the strongest possible `--near` hint
a related search can be given. Adoption is not bookkeeping, it is leverage.
