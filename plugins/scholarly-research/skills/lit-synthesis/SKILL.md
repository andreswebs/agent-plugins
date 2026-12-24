---
name: lit-synthesis
description: "Compose one cited, structured research report from a research question by running the sibling lit-* skills and reading what they return. Use when a research question needs one report document, when scattered findings from the other lit-* skills need to become one document, or when a report must state defensibly what the literature does not cover."
metadata:
  argument-hint: "a research question or topic, optionally a report language (default the question's language), an audience, or a named section plan"
---

# lit-synthesis

```bash
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-${PWD}/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/lit-synthesis" && echo "${AGENT_ARTIFACTS_DIR}/lit-synthesis"
date -u +%Y%m%dT%H%M%SZ
```

Run this once when the run opens, and use the two printed values, the
directory and the run's `<UTC>` stamp, for every path below.

This skill's own work is the plan, the verification and the report. Each
pipeline stage hands off to the sibling skill built for it — `lit-search`,
`lit-resolve`, `lit-snowball`, `lit-fulltext`, `arxiv` — and consumes the
files those skills write.

## Pipeline

1. **Frame the question.** Record the research question verbatim, the
   report language (`pt`, `en` or `ja`; default the question's language),
   the audience, and the section plan (the default below unless the
   question implies another shape). Derive 2 to 5 search strings covering
   the question's distinct concepts, each marked with its language for
   `lit-search`'s source table, and note the works already known to the
   requester as seeds. Done when the section plan is written down, every
   search string has a language, and the seeds are listed.
2. **Discovery.** Run `lit-search` with the strings. Read its reply for
   per-source totals, skipped sources and venue gaps — those numbers go
   into the report's search-coverage note, not just the hits count. Done
   when a hits file exists and its per-source coverage is recorded.
3. **Resolve and verify.** Run `lit-resolve` over the candidate hits; a
   hit that fails resolution is dropped and counted, and grey literature
   (reports, guidance, laws) keeps its URL identifier when no DOI exists.
   Done when every report candidate has a resolved record line and the
   drop count is known.
4. **Snowball when coverage needs it.** Run `lit-snowball` from the 3 to
   5 most load-bearing resolved works when the question is about a
   method's lineage, a field's founding results, or when discovery
   returned few hits and the citation graph is the honest next source.
   Done when either the snowball decision is "not needed" with a reason,
   or its edges extended the candidate pool and the pool was re-resolved.
5. **Full text for the works the synthesis leans on.** Run `lit-fulltext`
   for the works the report makes content claims about — `arxiv` when the
   work is on arXiv and equations or tables matter. Works cited only as
   context or lineage need no full text. Done when every work the report
   makes content claims about has its abstract or full text on disk.
6. **Negative results.** If a concept intersection yields nothing, that
   IS a finding, and the report states it explicitly: the strings
   searched, the sources run and skipped (with why), that no published
   work was found, and what the closest adjacent work is. A search
   failure is never reported as topic absence — a skipped or erroring
   source is named as untested, and the report says what was NOT
   searched. Done when every empty-handed concept has its
   searched-what-tried-what paragraph, or the report states that no
   concept came back empty.
7. **Compose the report.** Write
   `${AGENT_ARTIFACTS_DIR}/lit-synthesis/<slug>.<UTC>.report.md` (or the
   path the user named; never over an existing file) in the report
   language, in the section plan of step 1. The default plan:

   - **Fundamentals** — what the subject is, how it works, key
     terminology, with canonical references. When the requester needs the
     prerequisite path to *follow* the literature rather than a summary,
     say so and point at `fundamentals` instead of writing a study guide
     here.
   - **Documented applications** — what has specifically been done at the
     question's intersection. State explicitly when none exist.
   - **Papers, books, projects** — full citations with DOIs, grouped by
     the section's own logic, each with the one sentence that says why it
     is in the report.
   - **Practical challenges** — obstacles the literature reports for the
     question's domain.
   - **Alternative approaches** — competing or adjacent systems and
     methods.
   - **Computational uses** — software tools, datasets, computational
     research, when the topic has them.
   - **Sources** — every source by kind: resolved works, grey
     literature, full texts fetched (with their source, version and
     license from the `lit-fulltext` manifest), and the search-coverage
     note from step 2.

   Done when every citation in the body has a resolved record behind it,
   every content claim traces to an abstract or full text on disk, the
   negative-results paragraphs are in place, and the Sources section
   reconciles: nothing cited is missing there and nothing there is
   uncited.
8. **File and reply.** Reply with the report path, the record files it
   consumed (hits, resolved records, snowball edges, full-text
   manifests), the counts (candidates, resolved, cited, dropped), and the
   one-line coverage statement — which sources ran, which were skipped,
   which concepts came back empty. Done when the reply names every file
   and every count.

## Citation discipline

- **Never cite what was not resolved.** A citation rests on a resolved
  record — not a search snippet, not a snowball edge, not a title that
  looked right. The record is the citation's ground truth for authors,
  year, venue and DOI.
- **Content claims need content.** "X showed Y" requires Y to be visible
  in the work's abstract or full text on disk. With only the title and
  venue known, the report says what the work is, not what it found.
- **Counts are reported, not implied.** "Few works exist" is a number
  (service totals from the search reply) or it goes unsaid.
- **Drops are visible.** A candidate that failed resolution appears in
  the reply's drop count, so a shrinking candidate pool is a recorded
  event, not a quiet one.

## Pitfalls

- **The hits file is machinery, not the report.** The report's value is
  the reading order, the grouping and the verified claims; a report
  assembled by reformatting the hits file has done none of the work.
- **A single database is a single point of view.** OpenAlex, CiNii and
  BDTD cover different worlds; a report built on one source's totals
  reports that source's blind spot as the field's size. Name the sources
  that ran, and the ones that did not, in the coverage note.
- **Snowballing is discovery, not reading.** Citation edges feed the
  candidate pool of step 3, where verification happens; a work enters the
  report through the same resolved record as every other candidate.
- **Translation is a claim.** When the report language differs from a
  work's language, the report says the work is in that language and what
  was translated (title, abstract) — a silently translated citation is
  an unverifiable one.
