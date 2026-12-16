---
name: skill-wiki
description: "Skill wiki: a project's learnings about the skills it builds and uses, each tied to evidence under the artifacts root. Use to ingest the records that work on a skill left behind (a draft, a field test, an audit, a run's notes), to seed the wiki from a report or other documents, to brief an agent on what is known before it uses some skills, to show what is known about a skill, platform or tag, or to lint the wiki."
metadata:
  argument-hint: "ingest | seed <paths> | brief <skills> | show <id> | lint"
---

# Skill Wiki

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/skill-wiki" && echo "${AGENT_ARTIFACTS_DIR}/skill-wiki"
date -u +%Y%m%dT%H%M%SZ
```

Run this once when the run opens, and use the printed directory for every
path below and the stamp for `log.md` lines. `SKILL_DIR` is this file's
directory; every mechanical step is one command of the script, run from
the project root:

```sh
uv run "${SKILL_DIR}/scripts/wiki.py" <register | index | show | brief | lint>
```

The wiki has two layers. The **knowledge layer** is everything other work
left under the artifacts root (audits, field-test logs, run notes, guides,
decision records) plus any document the user hands over; the wiki never
edits it. The **wiki** is derived from it: one manifest per source, one
file per learning, one record per skill, each a Markdown file with YAML
front matter, linked by slug ids. **Evidence** is the rule that holds it
together: a learning exists only with a source and a locator behind it.

## Records

| Record   | Directory    | Front matter                                                                                                                                                                                                  |
| -------- | ------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| source   | `sources/`   | `id`, `kind`, `path`, `origin`, `platforms`, `date`; a `run` source may add `covers`                                                                                                                          |
| learning | `learnings/` | `id`, `title`, `kind` (fact, pitfall, method, decision, proposal), `evidence`, `affects` (skill ids), `platforms`, `tags`, `date`; a proposal adds `status` (open, applied, rejected); `absorbed` (below) |
| skill    | `skills/`    | `name`, `state`, `gates` (`source` and `outcome` pass or fail), optional `plugin` (the package it ships in), `derived-from` (source ids), `external` (governed outside this wiki), `override` (below)          |

- Source kinds default to guide, report, field-test, audit, review,
  handoff, plan, run and document; `config.yaml` may add more.
- An id is a readable slug and the file name: `api-guide`,
  `labs-report`, `api-cursor-paging-needs-key`.
- An evidence entry is `<source id>#<locator>`, the locator naming a
  section, a file inside a directory source, or a line: `labs-report#5.1`,
  `api-guide#references/access.md`.
- A learning's body states the rule as the behaviour to show next time,
  then quotes the evidence. A skill's body says what the evidence
  currently says about the skill.
- A `proposal` is a change the agent may not make itself: a bug or
  feature request against a skill it may not edit, or a step or interface
  change to any skill. It names the skill in `affects` and stays `open`
  until the user applies or rejects it. Every skill a proposal names has
  a skill record; a skill governed elsewhere gets one with
  `external: true` the first time it is named.
- `absorbed: <skill>#<file or section>` marks a fact, pitfall or method
  whose rule is now written into that skill. `brief` leaves it out unless
  given `--all`; `show` and the index keep it.
- **States**: `candidate`, `draft`, `verified` (the user judges it fit
  for use), `released` (published for others to use, in whatever form
  the project ships skills), `retired` (withdrawn; its record and
  evidence stay). The user sets states; the agent proposes a change and
  applies it on approval, unless a run's instructions grant it. Gates are
  evidence shown beside the state, never a rule lint enforces. When the
  user sets a state against the evidence, the record carries `override`,
  naming the registered source that records the decision; only the
  user's decision adds one.
- `covers` lists glob patterns, relative to the artifacts root (`**`
  crosses directories), naming the files a run produced, for example
  `<producer>/<slug>.<UTC>.*`. A file a pattern matches, or one under a
  matched directory, counts as registered, so a run's outputs need no
  manifest each; `lint` reports a pattern that matches nothing.
- `index.md` is generated. `log.md` is append-only, one line per change:
  `<UTC> <verb> <id>: <note>`, verbs `register`, `learn`, `confirm`,
  `absorb`, `propose`, `state`, `none`.

## Config

`config.yaml` in the wiki directory is optional. It tells `register` what
each subdirectory of the artifacts root holds; a subdirectory it does not
name registers each file as `document`, and the agent corrects the kind.

```yaml
producers:
  audits:              # subdirectory of the artifacts root
    kind: audit
  guides:
    kind: guide
    per-directory: true  # one source per child directory, not per file
    strip: -guide        # removed from the child's name to form its id
source-kinds: [seed]   # added to the default kinds
```

## Steps

Ingest and seed share these steps; seed starts by registering the
documents the user named with `--path`.

1. **Register sources.** Run `register` to draft a manifest for every
   artifact under the root that has none, or `register --path P --kind K
   --id ID --origin O` for a file outside the root. A run's own outputs
   (responses, result lists, records, manifests) are not registered one
   by one: register the run's notes as a `run` source and list the outputs
   in its `covers`, before running `register`. Open each drafted manifest,
   correct its kind, and fill `platforms` and the one-line summary. Done
   when `lint` reports no unregistered artifact and no drafted manifest
   still carries the "to be filled" line.
2. **Extract learnings.** Read each new source for what would change an
   agent's behaviour next time: a fact it relied on, a pitfall it hit, a
   method that worked, a decision the user took. Write one learning per
   item with its evidence locator. When an existing learning already says
   it, add this source to that learning's `evidence` instead of writing a
   second one, and log `confirm`. When a source shows a learning's rule
   written into its skill, set `absorbed` and log `absorb`. Done when
   every new source is cited by at least one learning or has a `none`
   line in `log.md` saying why.
3. **Record skills.** For each skill the new sources concern, create or
   update its record: a field test, run or audit becomes a gate with its
   outcome, a document it was distilled from goes in `derived-from`, and
   a learning that bears on it names it in `affects`. Where the evidence
   suggests a state change, propose it to the user. Done when every new
   field test, run and audit appears as a gate on its skill.
4. **Index and lint.** Run `index`, then `lint`, fix what it reports, and
   append the run's lines to `log.md`. Done when `lint` prints
   `0 problem(s)` and the log carries one line per source registered,
   learning written, confirmed or absorbed, and state changed.

**Show**: `show <id>` prints one record with everything linked to it in
both directions, and for a skill its evidence by source kind; for a
platform or tag, read that section of `index.md`; `index --mermaid <id>`
draws the neighbourhood.

**Brief**: `brief --skill <id> --platform <name>` (both repeatable)
prints what an agent about to use those skills on those platforms must
know: each skill's state and evidence, then every learning that affects
them that is not absorbed, by kind, with its rule and evidence, and the
open proposals. Learnings that affect only retired skills are left out
too; `--all` includes both. Read it whole before the task starts.
