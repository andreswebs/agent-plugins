# Re-probe: reconcile with the prior guide

Runs after steps 1 to 7 of `SKILL.md`, in re-probe mode only. The new file is
the candidate under `${AGENT_ARTIFACTS_DIR}/doc-nav/candidates/<platform>-docs-nav/SKILL.md`;
the prior guide stays untouched.

## 1. Carry the unprobeable sections wholesale

Copy the prior guide's `## Gotchas`, `## Tooling notes` and `## Recipes`
sections into the candidate, before writing anything else in them, then
annotate in place and append. Copy rather than retype: a retyped gotcha is the
one that goes missing, and nothing in the probe can rediscover it.

## 2. Carry what the template has no slot for

List the prior guide's headings against the template's, and carry everything
outside the template into `## Sections carried from the prior guide`. The
template guarantees the probe-derived sections are complete and by the same
mechanism loses anything outside it on every re-probe, so this diff is what
keeps a prior guide's worked examples, scoping blocks and quick-reference
tables alive.

## 3. Refresh only what the probe measures

Properties, affordances, confirmed absent, search, fast path, page map.

A probe can mark a recorded affordance false. It never deletes a gotcha: the
probe tests one URL at one moment, the gotcha was learned across a whole
research session, and a warning that does not reproduce today is usually
dormant rather than wrong. Annotate it with the date it failed to reproduce.

Each affordance's `Verified` date is the date that affordance was last
observed, never the date of the run. An affordance carried forward unprobed
keeps its old date, so its staleness stays visible.

## 4. Fill the changes block

The template's `## Changes since <date>` block sits immediately after the
frontmatter. List what was confirmed, what is newly false, and what is new. It
is deleted when the candidate is integrated.

## Done

The candidate's Gotchas, Tooling notes and Recipes each contain the prior
guide's section plus annotations and additions, none of the three has fewer
entries than before, and every prior heading is either present or carried.
Count the entries: gotchas are prose with inline formatting, and grepping for
one by a plain-text pattern returns false negatives that read as missing
content.
