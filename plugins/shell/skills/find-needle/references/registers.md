# Registers

Two different things are called a register here, and both matter.

## The three claim registers

Which kind of claim a statement is. A claim is never printed above the register
that produced it, and `report.md` composes its sections in this order so that a
reader who stops early has read only the stronger material.

### Register 1: facts

What a surface testified to, with the run that recorded it. An inode, a link
count, an mtime, a command found in a history file, a tool call found in a
transcript, a commit hash. Nothing in register 1 is a conclusion.

```text
| /w/wip/app.py | inode | 96399629 |
| /w/wip/app.py | nlink | 2 |
| /w/wip/app.py | colinked_path | /w/notes/modal/.assets/app.py |
```

The probes emit `haystack`, `hit`, `fact`, `event`, `orienteering` and `reason`
records, and all six are register 1.

### Register 2: inferences

What follows from the facts, labelled as following from them, with the facts
named. Every inference carries a confidence of `high`, `medium` or `low`, and
`PROVEN` accepts only `high`.

```text
- /w/wip/app.py and /w/notes/modal/.assets/app.py share inode 96399629 and are
  one artifact reached two ways, not two files. Register 2, from the inode and
  colinked_path facts of run 002.
- app.py was imported by CPython 313 on this machine (high confidence, run 003,
  witness /w/wip/__pycache__/app.cpython-313.pyc)
  - rests on the mtime of /w/wip/__pycache__/app.cpython-313.pyc
```

Two paths sharing an inode being one artifact is the only inference the report
makes on its own. Every other one comes from `probe-witness` and its table; see
[surfaces](surfaces.md).

The failure this register prevents is the quiet promotion of an inference into
a fact. "These are the same file" is register 2 wearing register 1's clothes,
and once it is written that way nobody can tell which part was measured.

### Register 3: hypotheses

What might be true and how to find out. Two passes, both written by you.

**Pass A, the Dreamer.** A free narrative connecting the evidence into a story.
Fabrication is permitted here, and encouraged: the story is where an
explanation nobody has thought of gets its first airing. Store it verbatim:

```sh
scripts/hunt.bash dream --hunt "${HUNT}" <"${STORY}"
```

The fence that makes being wrong safe is that `report.md` never reads this
file. It prints one line pointing at it and nothing out of it, and there is no
flag to change that. One pass per hunt; a second is refused.

**Pass B, the Skeptic.** Read the Dreamer's pass cold, as if someone else wrote
it. Delete everything contradicted by register 1. Rewrite each survivor as a
claim with the test that would show it false:

```sh
scripts/hunt.bash hypothesis --hunt "${HUNT}" \
    --claim "the wip copy was made first and the notes copy hardlinked to it." \
    --test "the editor local history for the wip path predates the notes directory."
```

A claim with no falsification test is refused, because a claim that cannot be
wrong is a story, and stories belong in pass A where being wrong is safe.
Status is `open`, `refuted` or `confirmed`.

Register 3 runs unseeded in this version. Nothing supplies the Dreamer with
anything but the evidence and its own reach.

## The two process registers

How the hunt is being conducted, which is a different axis from what is being
claimed.

**Deterministic.** The probes and `hunt`. Same inputs, same records, same
verdict, every time. Everything a verdict rests on is here, which is why a
probe run outside `hunt run` does not count: it left no record, so it cannot be
replayed.

**Non-deterministic.** You. Which needles to try, which axis to widen, which
story to tell in pass A, when a hit is the needle. None of it is reproducible
and all of it is where the hunt actually gets solved.

The journal is where the non-deterministic register leaves a trace the
deterministic one cannot hold:

```sh
scripts/hunt.bash note --hunt "${HUNT}" --kind fork --run 003 "widened to --all"
```

Kinds are `fork`, `decision`, `dropped`, `observation`, `filter` and
`manual-search`. A `filter` names the run whose output the reader narrowed by
judgment, such as dropping every row inside a vendored tree, so the narrowing
sits in the trail next to the run it applied to. `hunt run` writes a `fork`
itself whenever a flag departs from the declaration. Only `manual-search`
changes any state; see [surfaces](surfaces.md).

Keeping the two apart is what makes a hunt retraceable rather than merely
recorded. A reader of `report.md` can replay every deterministic step exactly,
and can see which of the non-deterministic ones a person chose to take.
