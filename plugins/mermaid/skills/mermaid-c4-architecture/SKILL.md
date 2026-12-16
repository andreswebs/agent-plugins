---
name: mermaid-c4-architecture
description: >
  Create C4 architecture diagrams using Mermaid syntax. Use when the user asks
  to diagram, document, or visualize software architecture — system context,
  containers, components, deployments, or request flows — even if they don't
  explicitly mention "C4" or "Mermaid". Also use when asked to create
  architecture documentation, show system relationships, or explain how
  software components interact.
---

# C4 Architecture Documentation

Generate architecture diagrams using the C4 model in Mermaid syntax. Diagrams render natively in GitHub, GitLab, Notion, and most documentation platforms.

## Workflow

1. **Determine audience and scope** — Ask who will read the diagrams. This drives which levels to create (see selection table).
2. **Explore the codebase** — Identify:
   - Entry points (APIs, UIs, CLI)
   - Data stores (databases, caches, file systems)
   - External integrations (third-party APIs, SaaS)
   - Deployment targets (cloud providers, containers, serverless)
   - Service boundaries (repos, packages, deployment units)
   - Team ownership boundaries (single team vs. multi-team)
3. **Select diagram levels** — Always create Context + Container. Add Component, Deployment, or Dynamic only when they add clear value.
4. **Generate diagrams** — Follow the essential rules. Load [references/c4-syntax.md](references/c4-syntax.md) for element syntax.
5. **Write output files** — One diagram per file, using the output conventions below.

## Diagram Level Selection

| Level | Mermaid Type   | Audience   | Shows                     | When to Create          |
| ----- | -------------- | ---------- | ------------------------- | ----------------------- |
| 1     | `C4Context`    | Everyone   | System + external actors  | Always                  |
| 2     | `C4Container`  | Technical  | Apps, databases, services | Always                  |
| 3     | `C4Component`  | Developers | Internal components       | Complex containers only |
| 4     | `C4Deployment` | DevOps     | Infrastructure nodes      | Production systems      |
| —     | `C4Dynamic`    | Technical  | Request flows (numbered)  | Complex workflows       |

**Default:** Context + Container is sufficient for most systems.

| Audience         | Recommended Levels                   |
| ---------------- | ------------------------------------ |
| Executives       | Context only                         |
| Product Managers | Context + Container                  |
| Architects       | Context + Container + key Components |
| Developers       | All levels as needed                 |
| DevOps           | Container + Deployment               |

## Essential Rules

1. **Every element needs**: name, type, technology (where applicable), description
2. **Unidirectional arrows only** — show the initiator; bidirectional arrows are ambiguous
3. **Action verb labels** — "Sends orders to", "Reads from", not "uses" or "communicates"
4. **Technology on arrows** — "JSON/HTTPS", "JDBC", "gRPC"
5. **Max 20 elements per diagram** — split complex systems into focused diagrams
6. **Always include a `title`** — e.g. `title System Context - Order Platform`

## Diagram Template

```mermaid
C4Context
  title System Context - [System Name]

  Person(user, "User", "Role description")
  System(app, "System Name", "What it does")
  System_Ext(external, "External System", "What it provides")

  Rel(user, app, "Action verb", "Protocol")
  Rel(app, external, "Action verb", "Protocol")
```

## Output Conventions

Write files to `docs/architecture/`:

| File                         | Content                       |
| ---------------------------- | ----------------------------- |
| `c4-context.md`              | System context diagram        |
| `c4-containers.md`           | Container diagram             |
| `c4-components-{feature}.md` | Component diagram per feature |
| `c4-deployment.md`           | Deployment diagram            |
| `c4-dynamic-{flow}.md`       | Dynamic diagram per flow      |

Each file should contain: a title, brief description, the Mermaid diagram in a fenced code block, and notes explaining key architectural decisions.

## Key Decision Points

- **Single team vs. multi-team**: Single team → microservices are containers. Multiple teams → promote each team's services to a software system. See [references/advanced-patterns.md](references/advanced-patterns.md).
- **Event-driven systems**: Show individual topics/queues as separate `ContainerQueue` elements, not a single "Kafka" box. See [references/advanced-patterns.md](references/advanced-patterns.md).
- **Shared libraries**: Don't model as containers — they're copied into services at build time, not deployed independently. See [references/common-mistakes.md](references/common-mistakes.md).
- **External systems**: Always black boxes (`System_Ext`). Never show their internals.

## References

Load on demand when you need syntax details, examples, or guidance:

- [references/c4-syntax.md](references/c4-syntax.md) — Element syntax, relationships, boundaries, styling, layout, full examples, and Mermaid limitations/workarounds
- [references/common-mistakes.md](references/common-mistakes.md) — Anti-patterns with wrong/correct comparisons
- [references/advanced-patterns.md](references/advanced-patterns.md) — Microservices, event-driven, CQRS, deployment, API gateway patterns
