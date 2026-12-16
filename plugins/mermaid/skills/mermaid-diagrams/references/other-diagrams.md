# Other Diagram Types

Reference for state diagrams, git graphs, gantt charts, pie charts, XY charts, and block diagrams.

## State Diagrams

Model state machines and lifecycle states.

### State Syntax

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Processing : start
    Processing --> Done : complete
    Processing --> Error : fail
    Error --> Idle : reset
    Done --> [*]
```

- `[*]` — start/end state
- `-->` — transition
- `state "Label" as s1` — named state with label

### Composite States

```mermaid
stateDiagram-v2
    [*] --> Active

    state Active {
        [*] --> Idle
        Idle --> Running : start
        Running --> Idle : pause
    }

    Active --> Inactive : deactivate
    Inactive --> Active : activate
    Inactive --> [*]
```

### Choices and Forks

```mermaid
stateDiagram-v2
    state check <<choice>>
    [*] --> check
    check --> Approved : if valid
    check --> Rejected : if invalid

    state fork_state <<fork>>
    Approved --> fork_state
    fork_state --> TaskA
    fork_state --> TaskB

    state join_state <<join>>
    TaskA --> join_state
    TaskB --> join_state
    join_state --> Complete
    Complete --> [*]
```

### Notes

```mermaid
stateDiagram-v2
    State1 --> State2
    note right of State1
        Important information
        about this state
    end note
    note left of State2 : Short note
```

## Git Graphs

Visualize branching strategies and version control flows.

### Git Graph Syntax

```mermaid
gitGraph
    commit
    commit
    branch develop
    checkout develop
    commit
    commit
    checkout main
    merge develop
    commit
```

### With Commit Details

```mermaid
gitGraph
    commit id: "init"
    commit id: "feat-1"
    branch feature
    checkout feature
    commit id: "wip"
    commit id: "done"
    checkout main
    merge feature id: "merge-feat" tag: "v1.0"
    commit id: "hotfix" type: HIGHLIGHT
```

**Commit types:** `NORMAL` (default), `REVERSE`, `HIGHLIGHT`

### Feature Branch Workflow

```mermaid
gitGraph
    commit
    branch develop
    checkout develop
    commit
    branch feature-a
    checkout feature-a
    commit
    commit
    checkout develop
    merge feature-a
    branch feature-b
    checkout feature-b
    commit
    checkout develop
    merge feature-b
    checkout main
    merge develop tag: "v1.0"
```

## Gantt Charts

Project timelines and task scheduling.

### Gantt Syntax

```mermaid
gantt
    title Project Timeline
    dateFormat YYYY-MM-DD

    section Planning
    Requirements     :a1, 2025-01-01, 7d
    Design           :a2, after a1, 5d

    section Development
    Backend          :b1, after a2, 14d
    Frontend         :b2, after a2, 14d

    section Testing
    Integration tests :c1, after b1, 5d
    UAT              :c2, after c1, 3d
```

### Task States

```mermaid
gantt
    dateFormat YYYY-MM-DD

    section Sprint 1
    Completed task    :done, t1, 2025-01-01, 3d
    Active task       :active, t2, after t1, 3d
    Future task       :t3, after t2, 3d
    Critical task     :crit, t4, after t3, 2d
    Milestone         :milestone, m1, after t4, 0d
```

**Task modifiers:** `done`, `active`, `crit` (critical path). Use `milestone` with `0d` duration.

### Date Formats

- `YYYY-MM-DD` — `2025-01-15`
- `HH:mm` — `14:30` (when `axisFormat` is time-based)
- Duration: `1d`, `5d`, `2w` (days, weeks)
- Dependency: `after taskId`

## Pie Charts

Show data distribution and proportions.

### Pie Syntax

```mermaid
pie
    title Language Distribution
    "JavaScript" : 40
    "Python" : 30
    "Go" : 20
    "Other" : 10
```

### With showData

```mermaid
pie showData
    title Build Time Breakdown
    "Compilation" : 45
    "Testing" : 30
    "Linting" : 15
    "Packaging" : 10
```

`showData` displays the values alongside labels.

## XY Bar Charts

Bar and line charts for data visualization (Mermaid v10.9+).

### XY Chart Syntax

```mermaid
xychart-beta
    title "Monthly Revenue"
    x-axis [Jan, Feb, Mar, Apr, May, Jun]
    y-axis "Revenue ($K)" 0 --> 100
    bar [30, 45, 60, 55, 70, 85]
    line [30, 45, 60, 55, 70, 85]
```

- `x-axis` — labels or range
- `y-axis` — label with optional min/max
- `bar` — bar series data
- `line` — line series data (can overlay on bars)

## Block Diagrams

Grid layouts with blocks of explicit width (Mermaid v10.9+). Use when the size of a box carries meaning, as in a mass comparison.

### Block Syntax

```mermaid
block-beta
columns 3
    a["Input"] b["Process"]:2
    c["Output"]:3
    a --> b
    b --> c
```

- `block-beta`: declaration; `columns N`: grid width (every row is filled left to right)
- `id["Label"]`: a block; `id:2`: the block spans two columns
- `space` / `space:2`: an empty cell or cells
- `a --> b`: an arrow; `a -- "label" --> b`: a labelled arrow
- `block:group:2 ... end`: a nested block spanning two columns

### Stacked Blocks of Different Widths

```mermaid
block-beta
columns 3
    i["interface"]:1
    space:2
    impl["implementation"]:3
```

The narrow block fills one column and `space:2` completes its row, so the wide block starts on the next row.
