---
name: fundamentals
description: "Build a fundamentals study guide: the prerequisite knowledge a target assumes, ordered as a path from what the reader already has up to the target, each topic with its place in a university curriculum, a checked reading and a self-check. Use when the user wants to know what to learn before they can follow a paper, book, chapter, lecture or course, asks for the fundamentals or prerequisites of a loose topic, or wants an existing fundamentals guide extended, narrowed or started from a different level."
metadata:
  argument-hint: "a paper, book or lecture (file or pasted text), or a topic, plus your background if you want it used"
---

# Fundamentals

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/fundamentals" && echo "${AGENT_ARTIFACTS_DIR}/fundamentals"
date -u +%Y%m%dT%H%M%SZ
```

Run this once when the run opens, and use the two printed values, the
directory and the run's `<UTC>` stamp, for every path below.

## Words

- **Target**: what the reader wants to be able to understand or do. A source is
  one way to state it, a topic is another.
- **Anchor**: the place in the target that a topic unlocks. For a source, a
  passage the reader can turn to: section, equation, figure, page or timestamp.
  For a loose topic, one of the agreed **outcomes**.
- **Floor**: what the reader is taken to know already. The path starts there.
- **Coursework**: settled knowledge that standard university courses teach and
  textbooks cover. It forms the **main path**.
- **Groundwork**: the field's own recent foundations, met mostly in papers. It
  forms the **bridge**, which follows the main path.

**The anchor test** decides what gets in. Take a reader who holds the floor and
every earlier entry, and who reads the target's own explanations. If they still
cannot follow a named anchor without this topic, it is in. Otherwise it is out,
however central it is to the field. Neighbouring work that the target compares
itself with usually fails, because the target explains as much of it as it uses.

## Steps

### 1. Settle the target and the floor

Infer the target from what was given:

- **A source**: read it first. The target is following all of it, unless the
  request points at a part.
- **A loose topic**: state the intention behind it, then turn it into three to
  five outcomes, each something the reader could be seen to do ("read a
  transition diagram"), and say what is left out.
- **A source whose text is not available**, only a title, link or DOI: ask for
  the text. If it cannot be had, work from a published table of contents or
  abstract as a loose topic, and say in the guide that the source was not read.

Take the floor from the background the user gave. Without one, use a first-year
undergraduate base in the target's kind of field, quantitative or not, and name
the subjects it holds.

Then echo the target, outcomes if any, and floor in one short message:

> You want to follow how Markov chains are used in papers on language-model
> reasoning, not to prove convergence theorems. By the end you could read a
> transition diagram, say what "memoryless" rules out, and follow a factorised
> joint probability. I am assuming first-year calculus and linear algebra. Is
> that right?

**Wait for the answer when the target is open**: a loose topic, or a source with
several plausible targets, such as a whole book. For a single paper, chapter or
lecture, carry on in the same turn. Carry on as well when the user said not to
stop or nobody can answer, and mark the target as assumed in the guide.

**Done when** the target, its outcomes if any, and the floor are written down,
and an open target has been answered or marked as assumed.

### 2. Build the ledger

Go through the target in order and list its load-bearing places: definitions,
equations, method steps, main claims, and the figures that carry an argument.
For a loose topic, go through the outcomes. Against each, write the concepts it
uses without explaining, and whether the target **cites** or silently
**assumes** each one. The assumed ones are what a bibliography cannot show, so
look hardest there: notation, the name of a method used as a verb, a result
invoked as "it follows that".

When a decomposition of the source already exists, such as an atoms or claims
file, use its entries as the list of places.

**Done when** every section in the target's scope has a ledger row or is noted
as assuming nothing beyond the floor.

### 3. Turn concepts into a path

1. Merge rows that name one topic, even when they come from different
   disciplines. One topic is one entry, carrying every anchor it unlocks.
2. Trace each topic down: what does it need that is not in the floor? Add those
   as topics too, and stop at the floor. An added topic's anchor is the one it
   unlocks through the topic that needs it.
3. Run the anchor test on each topic and drop the failures, keeping each one's
   name and reason for the appendix.
4. Set the depth: the least that unlocks the anchors, plus what to skip.
5. Sort into coursework and groundwork, then order each so that every topic
   comes after the ones it depends on. Where order is free, put the topic that
   unlocks the most anchors first.

A path usually holds 5 to 12 topics. With more, the target is too broad: propose
a narrower one or a split into several guides, and when nobody can answer,
build the narrower one and name what it leaves out.

**Done when** every topic has an anchor, a depth and its dependencies, and no
topic depends on a later one.

### 4. Choose and check the readings

Give each topic one main reading and at most one alternative. A text the target
cites is a good candidate when it teaches the topic rather than only using it.
Prefer a text that is legally free to read when it serves as well as a paid one.

Check each reading against a source outside your memory:

- **The text**: a library catalogue, publisher or author page, or DOI record
  confirms title, authors, edition and year. Replace a text that cannot be
  confirmed.
- **The chapter**: the table of contents of that same edition confirms number
  and title. When none can be found, name the term to look up in the index and
  give no chapter number.

Record the result as the reading's status:

| Status      | Meaning                                                    |
| ----------- | ---------------------------------------------------------- |
| `checked`   | Text and chapter (or whole paper) confirmed, with the link |
| `text only` | Text confirmed, contents not found, index term given       |
| `unchecked` | No lookup was possible in this run; recalled from memory   |

Without network access, build the guide with every reading `unchecked`, no
chapter numbers, and a note at the top saying so.

For the curriculum position, give the usual course and year as a general
judgement. Name a particular university's course only with a link to it. For
groundwork that no standard course covers, say so.

**Done when** every reading has a status, and every `checked` or `text only` one
has the link that confirmed it.

### 5. Write the guide

Follow [references/guide.md](references/guide.md) for the layout, the shape of
an entry and how to write a self-check. The guide points to where each topic is
taught; it explains a topic only as far as needed to say what it unlocks.

Save it to the path the user named. Otherwise save it to
`${AGENT_ARTIFACTS_DIR}/fundamentals/<slug>.<UTC>.fundamentals.md`, `<slug>`
naming the target. Beside it, under the same name with `.md` replaced by
`.records.jsonl` (by default `<slug>.<UTC>.fundamentals.records.jsonl`), write the
**readings file** that [references/readings.md](references/readings.md)
describes, one line per confirmed reading, so a reference manager can file them.
Leave it out when every reading is `unchecked`.

When a file already stands at a path the user named, write beside it with the
`<UTC>` stamp in the name, unless they asked to replace it.

**Done when** the file holds every section of the layout, each entry has every
field, each self-check has its answer, and the readings file holds every
`checked` and `text only` reading.

### 6. Hand it over

Reply with the paths of the guide and the readings file, the target and floor,
the path as a numbered list of topic names, and the count of readings in each
status. When the guide went to the default directory and the source is a local
file, offer to copy both files beside it.

## Changing an existing guide

Start from the newest version and keep whatever the change does not touch.
"Start lower on probability" extends that branch alone: trace it down to the new
floor, then run steps 3 to 5 for the added topics. A narrower target reruns the
anchor test on every topic. Write a new stamped file.
