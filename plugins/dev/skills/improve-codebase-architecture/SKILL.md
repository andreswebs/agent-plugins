---
name: improve-codebase-architecture
description: "Find deepening opportunities: refactors that turn shallow modules into deep ones, so code is easier to test and for agents to navigate. Use when asked to review or improve a codebase's architecture, to find refactoring opportunities or reduce coupling, or to make code more testable."
compatibility: Uses subagent support (subagent_type=Explore) for codebase exploration when available; falls back to direct Grep/Glob/Read. Writes Markdown reports under AGENT_ARTIFACTS_DIR; works fully offline. CONTEXT.md and docs/adr/ at the project root are optional inputs.
---

# Improve Codebase Architecture

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/improve-codebase-architecture" && echo "${AGENT_ARTIFACTS_DIR}/improve-codebase-architecture"
date -u +%Y%m%dT%H%M%SZ
```

Run this once when the run opens, and use the two printed values, the directory and the run's `<UTC>` stamp, for the report's path.

Surface architectural friction and propose **deepening opportunities** — refactors that turn shallow modules into deep ones. The aim is testability and AI-navigability.

## Gotchas

- **Mermaid renderer not guaranteed.** The report uses fenced ` ```mermaid ` blocks. Most modern viewers (GitHub, VS Code, Obsidian, Typora, MkDocs) render them; plain text editors won't. If the user's viewer doesn't render Mermaid, the diagram still reads as labelled code — but consider leaning more on ASCII diagrams for that user.
- **Prefer a Mermaid skill if one is loaded.** If a skill like `mermaid-diagrams` or `mermaid-c4-architecture` is available, use it to draft diagrams instead of improvising syntax. This skill does not duplicate Mermaid guidance — defer to the specialist (see [report.md](references/report.md)).
- **`CONTEXT.md` may not exist.** It is a project-root artifact (not inside this skill). If absent in Step 1, note its absence and proceed, taking the domain vocabulary from the project's own glossary wherever it lives (an AGENTS.md, a spec glossary, a README). Mention the absence in the report header. Do not create it speculatively; only create it in Step 3 if a decision crystallises a new term.
- **`docs/adr/` may not exist.** Same logic. If absent, proceed without ADR conflict checks in Step 2. Only create the directory in Step 3 if the user accepts an ADR offer.
- **Subagent availability.** This skill uses `subagent_type=Explore` in Step 1. If the agent platform doesn't support subagents, fall back to direct `Grep`/`Glob`/`Read` calls applying the same exploration heuristics.

## Glossary (cheat sheet)

Terms: **module**, **interface**, **implementation**, **depth**, **deep**, **shallow**, **seam**, **adapter**, **leverage**, **locality**.

Use these terms exactly in every suggestion — don't drift into "component", "service", "API", or "boundary". **Before writing any suggestion or report card, load [language.md](references/language.md)** for full definitions, examples, rejected alternatives, and the principles (deletion test, "interface is the test surface", one-adapter-vs-two).

This skill is _informed_ by two artifacts at the **project root** (not inside this skill): `CONTEXT.md` (the project's domain glossary) and `docs/adr/` (architecture decision records). The domain language gives names to good seams; ADRs record decisions the skill should not re-litigate. If either is absent, proceed without it.

## Process

### 1. Explore

Read the project's `CONTEXT.md` (or, without one, the project's own glossary wherever it lives) and any ADRs in `docs/adr/` relevant to the area you're touching first; if neither exists, skip and continue. When no area is named, read the ADRs whose titles name module structure or cross-cutting contracts, and grep the rest by each candidate's nouns in Step 2 before writing its callout.

Then use the Agent tool with `subagent_type=Explore` to walk the codebase. (Fallback: if subagents are unavailable, use Grep/Glob/Read directly with the same heuristics.) Don't follow rigid rules — explore organically and note friction:

- Where does understanding one concept require bouncing between many small modules?
- Where are modules **shallow** — interface nearly as complex as the implementation?
- Where have pure functions been extracted just for testability, but the real bugs hide in how they're called (no **locality**)?
- Where do tightly-coupled modules leak across their seams?
- Which parts of the codebase are untested, or hard to test through their current interface?

Apply the **deletion test** (see [language.md](references/language.md)) to anything you suspect is shallow: would deleting it concentrate complexity, or just move it? A "yes, concentrates" is the signal you want.

While the explorer runs, gather cheap census data yourself (per-package source vs test line counts, packages with no tests, the most-modified files) and leave the reading of code to the explorer, so the two do not duplicate. Re-read the lines behind every candidate you will mark Strong before writing it up; an explorer tends to return its brief confirmed, and a candidate built on a misread file:line is the costliest error the report can carry.

**Scoping.** Aim for 5–8 candidates, not 20. Better to present 3 strong candidates than 10 shallow ones. Ask the explorer for roughly twice the candidates the report will keep, so the cut to 5–8 happens by merging rather than by padding. If the codebase is large, focus on the area the user mentioned, or the most-modified files in recent history:

```sh
git log --since="${SINCE}" --name-only --pretty=format: -- "${SOURCE_GLOB}" | grep -v '^$' | sort | uniq -c | sort -rn | head -25
```

Stop exploring once you have enough material.

### 2. Present candidates as a Markdown report

**Before starting this step**, load [report.md](references/report.md) for the Markdown scaffold, candidate-section template, OS-specific open command, diagram patterns, and tone guidance. Follow it precisely — do not improvise the report structure.

**Diagrams.** Diagrams are Mermaid fenced blocks + ASCII. If a Mermaid-specialised skill is available (e.g. `mermaid-diagrams`, `mermaid-c4-architecture`), load it before drafting diagrams. This skill does not duplicate Mermaid syntax guidance — defer to the specialist.

Sub-steps:

1. **Write the file** as `${AGENT_ARTIFACTS_DIR}/improve-codebase-architecture/<slug>.<UTC>.architecture-review.md`, `<slug>` naming the area reviewed in a few hyphenated words.
2. **Build the content.** For each candidate, render a `###` section with this exact field order (full example in [report.md](references/report.md)):
   - **Title** (the `###` heading) — short, names the deepening
   - **Badge line** — `**Strength:** Strong/Worth exploring/Speculative · **Dependency:** in-process/local-substitutable/ports & adapters/mock` (categories defined in [report.md](references/report.md); when every candidate shares one category, state it once in the header block and omit it from the badge lines)
   - **Files** — fenced `text` block, monospaced list
   - **Before / After diagram** — Mermaid or ASCII, under `#### Before` and `#### After`
   - **Problem** — one sentence
   - **Solution** — one sentence
   - **Wins** — bullets, ≤6 words each, named in glossary terms (locality, leverage, etc.)
   - **ADR callout** (if applicable) — `> [!WARNING]` blockquote for a conflict, `> [!NOTE]` for an endorsement
3. **Use the right vocabulary.** CONTEXT.md vocabulary for the domain ("Order intake module", not "FooBarHandler" or "Order service"); [language.md](references/language.md) vocabulary for the architecture.
4. **Handle ADR conflicts.** If a candidate contradicts an existing ADR, only surface it when friction is real enough to warrant revisiting the ADR. Mark with a `> [!WARNING]` callout: _"contradicts ADR-0007 — but worth reopening because…"_. Don't list every theoretical refactor an ADR forbids. When an ADR already asks for the deepening (a "growth path" or a stated principle), say so in a `> [!NOTE]` callout quoting it; that is the strongest argument a candidate can carry.
5. **Lint and present.** Run `markdownlint-cli2 --fix` on the report, with the project's markdownlint config when one exists at the project root. Print the absolute path of the report so the user can open it in their preferred Markdown viewer. Optionally also offer to open it (`open` on macOS, `xdg-open` on Linux, `start` on Windows). Always print the path either way.

End the report with a **Top recommendation** section: which candidate you'd tackle first and why.

Do NOT propose interfaces yet. After the file is written, ask the user: "Which of these would you like to explore?"

### 3. Interview loop

Once the user picks a candidate, drop into an interview conversation. Walk the design tree with them — constraints, dependencies, the shape of the deepened module, what sits behind the seam, what tests survive.

Side effects happen inline as decisions crystallise:

- **Classifying the candidate's dependencies?** Load [deepening.md](references/deepening.md) for the dependency categories (in-process, local-substitutable, ports & adapters, mock) and the testing strategy each implies.
- **Naming a deepened module after a concept not in `CONTEXT.md`?** Add the term to the project-root `CONTEXT.md` using the format in [context-format.md](references/context-format.md). Create the file lazily if it doesn't exist.
- **Sharpening a fuzzy term during the conversation?** Update `CONTEXT.md` right there.
- **User rejects the candidate with a load-bearing reason?** Offer an ADR using the format in [adr-format.md](references/adr-format.md), framed as: _"Want me to record this as an ADR so future architecture reviews don't re-suggest it?"_ Only offer when the reason would actually be needed by a future explorer to avoid re-suggesting the same thing — skip ephemeral reasons ("not worth it right now") and self-evident ones.
- **Want to explore alternative interfaces for the deepened module?** Load [interface-design.md](references/interface-design.md) and follow the parallel sub-agent pattern.

If the session is non-interactive, stop after Step 2 and present the report path; defer the interview loop until the user resumes.
