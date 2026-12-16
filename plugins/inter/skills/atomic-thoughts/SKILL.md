---
name: atomic-thoughts
description: Atoms of thought. One .atoms.json DAG of atoms (statements, norms, questions, decisions, actions) with dependency edges, and the verbs over it. Extract a text's formulations ("decompose this text into atoms", "extract the claims and norms", "map the argument", "what does each source say?"). Plan a situation ("atomic plan", "decompose this task into atoms", "convert this plan to atoms"). Research a question ("research this", "why does X happen?", "what do we need to find out first?"), or a knowledge gap stated as a fact ("I need to know whether ...", "we have to work out what to measure"), into a research plan an independent agent can execute; the plan is the output, never the answer. Validate an .atoms.json ("validate this atomic plan"). Execute one wave by wave ("execute this atomic plan"). Elaborate on an atom or source of an existing graph ("elaborate on S3").
metadata:
  argument-hint: "a text to extract, a situation or prose plan to atomize, a question to research, or the path to a .atoms.json; add 'execute' to run it, or 'elaborate on <id>'"
---

# Atomic Thoughts

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/atomic-thoughts" && echo "${AGENT_ARTIFACTS_DIR}/atomic-thoughts"
date -u +%Y%m%dT%H%M%SZ
```

Run this once when the run opens, and use the two printed values, the
directory and the run's `<UTC>` stamp, for every path below.

An atom is the smallest unit of thought that expresses one idea, can be
checked on its own, and cannot hide a mistake. A graph of atoms is a DAG
whose edges carry exactly the information one atom needs from another. The
same graph serves two jobs: a **formulation set** decomposes a text that
already exists (statements and norms with derivation edges), and a **plan**
decomposes a situation still to be resolved (questions, decisions, actions,
one final). A formulation set is a plan with no plan kinds; a plan is a
formulation set with more kinds. Planning, validation, and execution are
separate layers: the planner proposes and never executes, the validator
checks before anything runs, the executor is memoryless and reads an atom
plus its dependencies' results, never the transcript.

## Branch

Decide from the argument, then read the named reference and follow its
steps. The user's verb decides first; with no verb, the nature of the input
decides. With no argument line at all, the input is the user's surrounding
message, read whole, and the branch is decided from that text.

- **Extract**: the input is a text that asserts or prescribes (a paper,
  essay, policy, manifesto, spec) and the job is to say what it claims. Read
  `references/extraction.md`.
- **Plan**: the input is a situation, something to be done, inline or in a
  file that is not an `.atoms.json`. A prose plan, runbook, or ticket list
  is a situation whose trajectory is already written. Read
  `references/planning.md`.
- **Research**: the input is a question to answer, something to find out.
  Read `references/research.md`; it plans the research and outputs the
  plan, never the answer.
- **Validate**: the input is a path to an `.atoms.json` and carries no
  execute verb. Read `references/validation.md`.
- **Execute**: the input is a path to an `.atoms.json` together with
  "execute", "run", or "carry out". Read `references/execution.md`; the
  structural check from validation runs first and an invalid plan is
  reported, never executed.
- **Plan and execute**: the input is a situation together with "follow it
  through", "carry it out", "do it", or "plan and run". Read
  `references/planning.md` and write the plan; when `check` exits 0, read
  `references/execution.md` and execute it on the same `<run>` stem. A
  failing `check` ends the run at the plan, reported as such.
- **Elaborate**: "elaborate on" an atom id or a source of an existing graph.
  Read the follow-up section of `references/extraction.md`.
- **Ask**: the input carries the work of two branches at once, and the verb
  does not say which is wanted: a design document that records decisions and
  leaves a question open, a spec that both prescribes and asks for a plan.
  Name the two branches it sits between and ask which one the user wants.
  Ask before reading any reference, since reading one has already chosen.

## Schema

```json
{
  "source": "the text's title or path, or the situation verbatim (its path when long)",
  "contribution": "what the text argues, or what executing the plan delivers, answer-equivalent to the situation",
  "run": "nightly-export.20261013T101500Z",
  "recorded_at": "2026-10-13",
  "revision": 1,
  "context": ["informational fact no atom needs", "contingency the plan does not commit to checking"],
  "groups": {"Givens": "one-sentence conclusion", "Diagnosis": "what this phase establishes"},
  "atoms": [
    {"id": "S1", "kind": "statement", "text": "Given fact taken from the situation.", "source": "situation", "group": "Givens", "dependsOn": []},
    {"id": "S2", "kind": "statement", "text": "Claim attributed to a cited work.", "source": "Author Year", "refs": ["docs/runbook.md"], "group": "Givens", "dependsOn": []},
    {"id": "N1", "kind": "norm", "text": "Constraint every affected action must honor!", "group": "Constraints", "dependsOn": []},
    {"id": "Q1", "kind": "question", "text": "What is the one unknown this resolves?", "group": "Diagnosis", "dependsOn": ["S1"], "verify": "how the answer is checked"},
    {"id": "D1", "kind": "decision", "text": "Which of the options holds, given Q1?", "group": "Diagnosis", "dependsOn": ["Q1"], "options": ["config", "code"]},
    {"id": "A1", "kind": "action", "text": "Do exactly one thing.", "group": "Fix", "dependsOn": ["D1", "N1"], "when": {"D1": "config"}, "input": {"key": "<result_of_D1>"}, "verify": "observable condition that proves it worked"},
    {"id": "A2", "kind": "action", "text": "Carry out the sub-plan.", "group": "Fix", "dependsOn": ["D1"], "when": {"D1": "code"}, "plan": "fix-code.atoms.json"},
    {"id": "F1", "kind": "final", "text": "Assemble the deliverable from its inputs.", "group": "Fix", "dependsOn": ["A1", "A2"]}
  ]
}
```

| kind | id prefix | what it is | result when done |
| --- | --- | --- | --- |
| `statement` | S | a truth-apt claim: a fact the plan takes as known, or a claim the text asserts or attributes | itself |
| `norm` | N | a constraint or guideline that can be obeyed or violated, rendered as an imperative; every action it binds lists it in `dependsOn` | itself |
| `question` | Q | one unknown to resolve; its result is a self-contained fact | a statement |
| `action` | A | one operation with a `verify` condition, or a delegation to a sub-plan via `plan` | evidence that `verify` held, or the sub-plan's final result |
| `decision` | D | one choice among `options`, made from its dependencies' results | one option label |
| `final` | F | exactly one per plan, the sink: assembles the deliverable | the deliverable |

Classification test for the two base kinds: if it can be true or false it
is a statement; if it can be obeyed or sabotaged it is a norm.

Field rules:

- `run` is the `<slug>.<UTC>` file name of the run's stem (see Artifacts), and
  `recorded_at` the UTC date this revision of the graph was formed. Every
  revision of the run keeps `run`; a sub-plan names its own. Together, `run`
  and an atom's `id` are the atom's identity outside the file. `revision` is
  1 for a graph's first write; a corrected `v2` and each `contract` output
  carry the previous revision plus one.
- `id` is the kind's prefix and a number, unique within the run and stable:
  a revision keeps every surviving atom's id, a new atom takes a number no
  atom and no `retired` entry holds, and `retired` lists the ids earlier
  revisions dropped. `contract` maintains `retired` itself, and marks each
  statement it creates with `contractedFrom`, the retired atom whose result
  it holds.
- `source` on a statement is `situation` (taken from the situation),
  `assumption` (taken on faith and re-checked by the final), or a citation
  (`Author Year`, `Author, Title`, a descriptive label for an unnamed
  source) naming what it was extracted from. Absent when the atom is the
  text's own voice or derives from its `dependsOn`.
- `refs` lists identifiers of what the atom is about outside the graph,
  copied verbatim from the input: a path, a URL, a ticket key, a record ID.
  Only identifiers the input itself gives; an atom the input names nothing
  for has no `refs`.
- `dependsOn` is a conjunction: every atom whose text or result this atom
  needs, including the givens it uses and the norms that bind it. Atoms
  taken directly from the input have an empty list. A scheduling order in
  the source is not a dependency; `waves` derives the schedule.
- `input`, on actions only, names parameters that are values or
  `<result_of_ID>` references, and each referenced ID appears in
  `dependsOn`. When the input is simply what a dependency produced, the edge
  alone is the input. A question names what it reads in its text.
- `plan` on an action delegates to a sub-plan file; the sub-plan's
  `contribution` is the atom's `verify`, and its final result is the atom's
  result. Paths in `plan` and in `source` are relative to the artifact's own
  directory.
- `when` gates an atom on a decision's outcome (`{"D1": "config"}`); the
  decision is in `dependsOn` and the label is one of its `options`. Atoms
  on the unchosen branch are skipped, and their dependents still run.
- `note` records a deliberate deviation, such as an edge omitted to break a
  cycle in the source.
- `group` is the phase or theme; `groups` maps each to its one-sentence
  conclusion for the markdown.
- `context` holds facts no atom needs and contingencies the plan does not
  commit to checking; they render as a section and stay out of the graph.
- `status` (`done`, `failed`, `skipped`), `result`, `citation` and the
  atom's own `recorded_at` exist only in the execution state file, never in
  the plan. A `result` is a self-contained sentence or value; when it runs
  longer than that (a table, a citation list, a transcript), write it to the
  run's `results/` directory and let `result` be that path, so the state
  file stays readable. A result that came from a source carries a
  `citation`: the file and a verbatim passage of it, 8 to 300 characters,
  or the URL or command that produced it.

## Invariants

Every branch judges atoms against the same bar. Extraction and planning
write to it, validation reports against it, execution stops when it breaks.

Every atom:

- **Atomic**: one idea, one operation; "search and filter" is two atoms, "if
  needed" is a hidden decision atom, and a bundle of operations is a
  sub-plan.
- **Faithful edges**: every needed dependency is present and every present
  one is needed. In a formulation set only edges the text asserts or clearly
  implies; zero edges is a valid result, and invented structure is worse
  than none.
- **DAG**: no cycles. A plan has exactly one final and every other atom on a
  path to it.

Plan atoms also:

- **Self-contained**: the text plus the results of `dependsOn` are all an
  executor needs; nothing is pulled from the transcript or the reader's
  memory.
- **Explicit inputs**: every parameter an action takes as a value is named
  in `input` or in the text.
- **Verifiable**: an atom carries the observable condition that proves it
  done, so it cannot hide a mistake.
- **Answer-equivalent**: the final atom, given its inputs, answers the
  situation in `source`; `contribution` states that answer's shape.
- **Reduced**: every atom is strictly simpler than the situation; an atom
  that restates the whole problem is a smell.

Formulation atoms also:

- **Faithful text**: a positive rendering of what was claimed or prescribed,
  compressed without distortion, never a description of what was studied.

## Artifacts

Every file of one run shares a stem, written `<run>` throughout this skill:

```text
${AGENT_ARTIFACTS_DIR}/atomic-thoughts/<slug>.<UTC>
```

`<slug>` is derived from the input and `<UTC>` is the stamp the block at the
top printed, so a run's files sort together and no run overwrites another.
The input file is never overwritten.

- `<run>.atoms.json`: the graph, the source of truth
- `<run>.atomic.md`: the markdown, rendered by the `markdown` command,
  never by hand
- `<run>.validation.md`: the validation report
- `<run>.state.json`: the execution state, a copy of the plan with `status`
  and `result` filled in
- `<run>.results/<ID>.md`: one file per atom whose result is longer than a
  sentence, referenced from `state.json`; the directory is the run's audit
  trail

A path the user gives names where the **deliverable** goes, the thing
`contribution` describes. The plan's own artifacts stay in
`${AGENT_ARTIFACTS_DIR}/atomic-thoughts/` unless the user names a path for
them.

In chat, give a short summary and the paths, never the full content.

## Script

`scripts/atoms_dag.py` pins the mechanical part of every branch:

```sh
uv run "${SKILL_DIR}/scripts/atoms_dag.py" check    "${PLAN}"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" markdown "${PLAN}" > "${PLAN%.atoms.json}.atomic.md"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" waves    "${PLAN}" --state "${STATE}"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" mermaid  "${PLAN}"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" contract "${PLAN}" --state "${STATE}" --out "${NEXT}"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" record   "${PLAN}" --state "${STATE}" "${ID}" --status done --result "${RESULT}"
uv run "${SKILL_DIR}/scripts/atoms_dag.py" record   "${PLAN}" --state "${STATE}" "${ID}" --status done --result "${RESULT}" \
  --cite-file "${FILE}" --quote "${PASSAGE}"   # or --cite-ref "${URL}"
```

`check` exits 1 on structural errors (unknown kinds, dangling or cyclic
edges, missing final, result references outside `dependsOn`, bad `when`
gates, missing or invalid sub-plans, a malformed `run`, `recorded_at`,
`revision` or `id`, a retired id taken again, a `contractedFrom` naming no
retired id, a sub-plan sharing its parent's `run`) and warns on a missing
`run`, `recorded_at` or `revision`, dead atoms, actions
without `verify`, compound action text, and groups without a conclusion; on
a formulation set the plan-only rules are skipped. `markdown` renders the
graph in the notes template, escaping text so it survives renderers and
`markdownlint --fix`, opens with an executor preamble when the graph has
questions (how to record results, substitute `<result_of_ID>`, and deliver
the final), and appends the mermaid graph and, for a plan, the waves.
`waves` prints the execution frontier layer by layer, honoring
`status` from a state file and reporting a malformed `transitions` log.
`mermaid` renders the DAG alone. `record` writes one atom's `status` and
`result` into the state file, creating it from the plan when absent with
every statement and norm already `done` (their result is their own text),
stamps the atom's `recorded_at` (today in UTC, or `--date`), stores a
`citation` from `--cite-file` with `--quote` (with the file's SHA-256) or
`--cite-ref`, and refuses to write an unknown id, a decision result that is
not one of its option labels, a result that names a file which does not
exist, a quote that does not occur in its file once whitespace is
collapsed, or a second result for an atom already `done` unless `--force`
is passed; it then prints
the next frontier. `contract` folds a plan plus its state into
the same question with more known: resolved atoms become givens, settled
`when` gates resolve away, the unchosen and the blocked leave the graph,
givens nothing remaining reads are released, and the hop is appended to
`transitions` in the state file; the folded plan keeps `run`, takes
`recorded_at` from `--date` or today and the next `revision`, and adds
every id that left the graph to `retired`. It warns when a fold is not strictly
simpler or when a released given is still read, which is a dropped fact.
`assets/atoms.schema.json` is the JSON Schema of an `.atoms.json` file, for
any tool that reads one.

`evals/test_goldens.py` locks the script's output on fixture graphs; run it
after any change to the script. `evals/run_evals.py` runs the cases in
`evals/evals.json` (seeded defects through the validation branch with a
without-skill baseline arm, routing, and triggering with near-misses), one
non-interactive client run per arm; run it after any change to the
references or the description:

```sh
uv run "${SKILL_DIR}/evals/test_goldens.py"
uv run "${SKILL_DIR}/evals/run_evals.py" --only 'route-*'
```
