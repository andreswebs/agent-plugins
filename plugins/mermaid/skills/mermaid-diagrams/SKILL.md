---
name: mermaid-diagrams
description: >
  Use this skill when creating diagrams with Mermaid syntax — class diagrams
  (domain models, OOP design), sequence diagrams (API flows, interactions),
  flowcharts (processes, algorithms, user journeys), entity relationship diagrams
  (database schemas), C4 architecture diagrams (system context, containers,
  components), architecture diagrams (cloud infrastructure), state diagrams,
  git graphs, gantt charts, or pie/bar charts. Activate when the user asks to
  "diagram", "visualize", "model", "map out", "show the flow", or when explaining
  system architecture, database design, code structure, or application flows —
  even if they don't explicitly mention "Mermaid" or "diagram".
---

# Mermaid Diagrams

Create diagrams using Mermaid's text-based syntax. All diagrams start with a type declaration followed by definition content inside a ` ```mermaid ` fenced code block. Use `%%` for comments.

## Workflow

1. **Select diagram type** — match the user's need to a type from the selection guide below
2. **Use the quick syntax reference** — follow the pattern for the chosen type
3. **Load detailed reference** — for complex diagrams, read the relevant `references/` file for full syntax
4. **Build incrementally** — start with core elements, add relationships, then refine with styling/notes
5. **Output as a fenced code block** — use ` ```mermaid ` fencing so it renders in Markdown-compatible tools

## Diagram Type Selection

| User Need                                            | Diagram Type     | Declaration                                 |
| ---------------------------------------------------- | ---------------- | ------------------------------------------- |
| Domain models, OOP design, entity relationships      | Class Diagram    | `classDiagram`                              |
| API flows, auth sequences, component interactions    | Sequence Diagram | `sequenceDiagram`                           |
| Processes, algorithms, decision trees, user journeys | Flowchart        | `flowchart TD`                              |
| Database schemas, table relationships                | ERD              | `erDiagram`                                 |
| System context, containers, components (C4 model)    | C4 Diagram       | `C4Context` / `C4Container` / `C4Component` |
| Cloud infrastructure, services, deployments          | Architecture     | `architecture-beta`                         |
| State machines, lifecycle states                     | State Diagram    | `stateDiagram-v2`                           |
| Branching strategies, version control                | Git Graph        | `gitGraph`                                  |
| Project timelines, scheduling                        | Gantt Chart      | `gantt`                                     |
| Data distribution, proportions                       | Pie Chart        | `pie`                                       |
| Block layouts, proportional boxes, mass comparisons  | Block diagram    | `block-beta` ([reference](references/other-diagrams.md#block-diagrams)) |

## Quick Syntax Reference

### Class Diagram

```mermaid
classDiagram
    Title -- Genre
    Title *-- Season
    Title *-- Review
    User --> Review : creates

    class Title {
        +string name
        +int releaseYear
        +play()
    }
```

Relationships: `--` association, `*--` composition, `o--` aggregation, `<|--` inheritance, `<..` dependency, `<|..` realization

### Sequence Diagram

```mermaid
sequenceDiagram
    participant User
    participant API
    participant DB

    User->>API: POST /login
    API->>DB: Query credentials
    DB-->>API: User data
    alt Valid
        API-->>User: 200 OK + JWT
    else Invalid
        API-->>User: 401 Unauthorized
    end
```

Arrows: `->>` sync, `-->>` response, `-)` async. Blocks: `alt/else/end`, `opt/end`, `loop/end`, `par/end`.

### Flowchart

```mermaid
flowchart TD
    Start([Start]) --> Auth{Authenticated?}
    Auth -->|No| Login[Login page]
    Auth -->|Yes| Dashboard[Dashboard]
    Login --> Validate{Valid?}
    Validate -->|Yes| Dashboard
    Validate -->|No| Error[Error] --> Login
```

Directions: `TD`/`TB`, `BT`, `LR`, `RL`. Shapes: `[]` rect, `([])` rounded, `{}` diamond, `[()]` cylinder, `(())` circle.

### ERD

```mermaid
erDiagram
    USER ||--o{ ORDER : places
    ORDER ||--|{ LINE_ITEM : contains
    PRODUCT ||--o{ LINE_ITEM : includes

    USER {
        int id PK
        string email UK
        string name
    }
```

Cardinality: `||` exactly one, `|o` zero or one, `}|` one or many, `}o` zero or many. Line: `--` non-identifying, `..` identifying.

### C4 Context

```mermaid
C4Context
    title System Context
    Person(user, "User", "End user")
    System(app, "Application", "Main system")
    System_Ext(ext, "External API", "Third-party")

    Rel(user, app, "Uses")
    Rel(app, ext, "Calls", "HTTPS")
```

Elements: `Person`, `System`, `System_Ext`, `SystemDb`, `SystemQueue`. Add `_Ext` suffix for external. Use `C4Container` and `C4Component` for deeper levels.

## References

Load these for detailed syntax when building complex diagrams:

- [references/class-diagrams.md](references/class-diagrams.md) — relationships, multiplicity, visibility, methods/properties
- [references/sequence-diagrams.md](references/sequence-diagrams.md) — messages, activations, loops, alt/opt/par blocks, notes
- [references/flowcharts.md](references/flowcharts.md) — node shapes, connections, subgraphs, styling
- [references/erd-diagrams.md](references/erd-diagrams.md) — entities, cardinality, keys, attributes, data types
- [references/c4-diagrams.md](references/c4-diagrams.md) — context, container, component, boundaries
- [references/architecture-diagrams.md](references/architecture-diagrams.md) — groups, services, edges, icons
- [references/advanced-features.md](references/advanced-features.md) — themes, styling, configuration, layout, export
- [references/other-diagrams.md](references/other-diagrams.md) — state diagrams, git graphs, gantt charts, pie charts, block diagrams

## Guidelines

- **One diagram, one concept** — split complex systems into multiple focused diagrams
- **Meaningful labels** — use clear names that match code/database identifiers
- **Start simple** — add complexity incrementally; overloaded diagrams lose clarity
- **Use comments** — `%%` comments explain non-obvious relationships
- **Escape special characters** — avoid raw `{}` in labels; use quotes for text with special characters
- **Validate syntax** — misspellings and unknown keywords break diagrams silently
