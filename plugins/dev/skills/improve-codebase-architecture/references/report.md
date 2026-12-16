# Report Format

The architectural review is rendered as a single self-contained Markdown file under `${AGENT_ARTIFACTS_DIR}`. Markdown keeps the report portable, diffable, and viewable without internet access. Mermaid handles graph-shaped diagrams as fenced ` ```mermaid ` code blocks — most modern Markdown viewers (GitHub, VS Code, Obsidian, Typora, MkDocs Material) render them natively. ASCII-art and Unicode-box diagrams handle the more editorial visuals (mass diagrams, cross-sections, call-graph collapse). Mix the two — don't lean on Mermaid for everything, it'll start to look generic.

If the agent has access to a **Mermaid-specialised skill** (e.g. `mermaid-diagrams`, `mermaid-c4-architecture`), load that skill before drafting diagrams in this report. It will produce higher-quality Mermaid output than improvising. Same for ASCII diagrams if a relevant skill exists. This skill does not duplicate Mermaid syntax guidance — defer to the specialist.

## File path and opening the report

Each run gets a fresh file, never an overwrite.

- **Filename:** `${AGENT_ARTIFACTS_DIR}/improve-codebase-architecture/<slug>.<UTC>.architecture-review.md`, with the directory and stamp printed by the block at the top of the skill.
- **Show the report to the user:** since this is plain Markdown, the simplest thing is to print the absolute path and let the user open it in their preferred viewer. Optionally also offer to open it:
  - macOS: `open <path>` (opens in default `.md` handler)
  - Linux: `xdg-open <path>`
  - Windows: `start <path>`
- Always print the absolute path so the user can find it regardless of what tool opens.

## Scaffold

The whole report is one Markdown file. Use this skeleton:

```md
# Architecture review — {{repo name}}

_Generated: {{YYYY-MM-DD HH:MM}} UTC_

**Legend:** solid box = module · dashed line = seam · red arrow = leakage · thick box = deep module.

> CONTEXT.md: present / absent
> docs/adr/: N ADRs reviewed / not present
> Dependency: {{category}} for every candidate (only when all share one; the badge lines then omit it)

---

## Candidates

### 1. {{Candidate title}}

…(see "Candidate section" below)

### 2. {{Candidate title}}

…

---

## Top recommendation

**{{Candidate title}}** — one sentence on why. [Jump to candidate ↑](#1-candidate-title)
```

No introduction paragraph — straight into the candidates. The diagrams carry the weight.

## Candidate section

Each candidate is its own `###` section. Fields in this exact order:

1. **Badge line** — first line under the heading, as inline tags:
   `**Strength:** Strong · **Dependency:** in-process`
   Strength is one of `Strong`, `Worth exploring`, `Speculative`. Dependency is one of:
   - `in-process`: pure computation or in-memory state, no I/O
   - `local-substitutable`: a dependency with a local test stand-in (PGLite, an in-memory filesystem)
   - `ports & adapters`: your own service across a network, behind a port with a test adapter
   - `mock`: a third-party service you do not control, mocked in tests

   When every candidate shares one category, state it once in the header block and omit it from the badge lines.
2. **Files** — fenced block, language `text`, monospaced list.
3. **Before / After diagram** — the centrepiece. Two diagrams under sub-headings `#### Before` and `#### After`. See patterns below.
4. **Problem** — one sentence under `**Problem.**`.
5. **Solution** — one sentence under `**Solution.**`.
6. **Wins** — bullet list, ≤6 words each, named in glossary terms (locality, leverage, etc.).
7. **ADR callout** (if applicable) — a `> [!WARNING]` blockquote (GitHub callout syntax) when a candidate contradicts an ADR; a `> [!NOTE]` blockquote quoting the ADR when one already asks for the deepening.

If the diagram needs a paragraph to be understood, redraw the diagram.

### Example candidate

````md
### 1. Collapse the Order intake pipeline

**Strength:** Strong · **Dependency:** in-process

**Files**

```text
src/orders/handler.ts
src/orders/validator.ts
src/orders/repo.ts
src/pricing/client.ts
```

#### Before

```mermaid
flowchart LR
  A[OrderHandler] --> B[OrderValidator]
  B --> C[OrderRepo]
  C -.leak.-> D[PricingClient]
  classDef leak stroke:#dc2626,stroke-width:2px;
  class C,D leak
```

#### After

```mermaid
flowchart LR
  A[OrderIntake] --> D[PricingClient]
  classDef deep fill:#0f172a,color:#fff,stroke-width:2px;
  class A deep
```

**Problem.** Order intake is shallow — interface nearly matches the implementation, and pricing leaks across the seam at `OrderRepo`.

**Solution.** Collapse handler + validator + repo into one deep `OrderIntake` module; pricing becomes an explicit dependency injected at construction.

**Wins**

- Locality: bugs concentrate in one module
- Leverage: one interface, N call sites
- Tests hit one interface
- Delete 3 shallow wrappers

> [!WARNING]
> Contradicts ADR-0007 (separate validator) — but worth reopening because validation has grown trivial and the seam is the source of every pricing leak.
````

## Diagram patterns

Pick the pattern that fits the candidate. Mix them. Don't make every diagram look the same — variety is part of the point. If a `mermaid-*` or ASCII-diagram skill is available, prefer it over improvising syntax.

### Mermaid graph (the workhorse for dependencies / call flow)

Use a Mermaid `flowchart` or `graph` when the point is "X calls Y calls Z, and look at the mess." Style with `classDef` to colour leakage edges red and the deep module dark. Sequence diagrams (`sequenceDiagram`) work well for "before: 6 round-trips; after: 1."

### ASCII boxes-and-arrows (when Mermaid is overkill or unavailable)

For small modules and clear "before vs after thickness":

```text
Before:                          After:
┌────────┐ ┌────────┐ ┌────────┐  ┌──────────────────────────┐
│Handler │→│Validatr│→│  Repo  │  │      OrderIntake         │
└────────┘ └────────┘ └────────┘  │  (handler+validatr+repo) │
                ↘                  └──────────────────────────┘
              ┌──────────┐                  ↓
              │ Pricing  │←─leak            ┌──────────┐
              └──────────┘                  │ Pricing  │
                                            └──────────┘
```

Reach for ASCII when you want the "after" diagram to feel like one thick deep module with greyed-out internals — Mermaid won't render that with the right weight.

### Cross-section (good for layered shallowness)

ASCII stack showing layers a call passes through. Before: 6 thin layers each doing nothing. After: 1 thick band labelled with the consolidated responsibility.

```text
Before:                After:
═══════════════════    ═══════════════════
  HTTP handler          OrderIntake
─ ─ ─ ─ ─ ─ ─ ─ ─ ─    (handles HTTP through
  Controller            persistence in one
─ ─ ─ ─ ─ ─ ─ ─ ─ ─    module — pricing is
  Service               the only seam)
─ ─ ─ ─ ─ ─ ─ ─ ─ ─    ═══════════════════
  Repository
─ ─ ─ ─ ─ ─ ─ ─ ─ ─
  DAO
─ ─ ─ ─ ─ ─ ─ ─ ─ ─
  Postgres
═══════════════════
```

### Mass diagram (good for "interface as wide as implementation")

Two rectangles per module, interface on top of implementation. Before: the interface rectangle is as tall as the implementation (shallow). After: the interface is short and the implementation tall (deep). Draw it in ASCII:

```text
Before (shallow):          After (deep):
┌──────────────────┐       ┌──────────────────┐
│                  │       │    interface     │
│    interface     │       └──────────────────┘
│                  │       ┌──────────────────┐
│                  │       │                  │
└──────────────────┘       │                  │
┌──────────────────┐       │  implementation  │
│                  │       │                  │
│  implementation  │       │                  │
│                  │       │                  │
│                  │       │                  │
└──────────────────┘       └──────────────────┘
```

Mermaid `block-beta` is an alternative only when the loaded Mermaid skill's reference covers it.

### Call-graph collapse

Before: a tree of function calls rendered as a Mermaid flowchart. After: the same tree collapsed into one box, with the now-internal calls shown faded (Mermaid `style X opacity:0.3`) inside it or in a Mermaid `subgraph`.

## Style guidance

- Plain English, concise — but the architectural nouns and verbs come straight from [language.md](language.md). Concision is not an excuse to drift.
- Keep prose sparse. If a sentence could be a bullet, make it a bullet. If a bullet could be cut, cut it.
- One accent for emphasis: GitHub callouts (`> [!NOTE]`, `> [!WARNING]`, `> [!TIP]`); a viewer that does not render them still shows a legible blockquote.
- Keep diagrams compact. A Mermaid flowchart with more than ~10 nodes is usually a sign the diagram is doing too much — split it or zoom in.
- Use code-fence languages so syntax highlighting works: ` ```mermaid `, ` ```text `, ` ```ts `, etc.

## Tone

**Use exactly:** module, interface, implementation, depth, deep, shallow, seam, adapter, leverage, locality.

**Never substitute:** component, service, unit (for module) · API, signature (for interface) · boundary (for seam) · layer, wrapper (for module, when you mean module).

**Phrasings that fit the style:**

- "Order intake module is shallow — interface nearly matches the implementation."
- "Pricing leaks across the seam."
- "Deepen: one interface, one place to test."
- "Two adapters justify the seam: HTTP in prod, in-memory in tests."

**Wins bullets** name the gain in glossary terms: _"locality: bugs concentrate in one module"_, _"leverage: one interface, N call sites"_, _"interface shrinks; implementation absorbs the wrappers"_. Don't write _"easier to maintain"_ or _"cleaner code"_ — those terms aren't in the glossary and don't earn their place.

No hedging, no throat-clearing, no "it's worth noting that…". If a term isn't in [language.md](language.md), reach for one that is before inventing a new one.

## Top recommendation section

One paragraph at the end. Candidate name (linked to its heading), one sentence on why. That's it.

```md
## Top recommendation

**[Collapse the Order intake pipeline](#1-collapse-the-order-intake-pipeline)** — every other candidate becomes easier once the intake seam stops leaking pricing.
```
