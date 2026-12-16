# Understanding Unfamiliar Code and Picking Where to Start

Three techniques: Identify Hotspots (prioritize refactoring effort), Draw Dependency Graphs (build a mental model of impact), Exploratory Refactoring (learn code by changing it, then throwing the changes away).

## Identify Hotspots

Use when you need a plan for a whole codebase: where to invest limited refactoring time, or where to start when everything looks urgent. "When everything is urgent, nothing is."

Hotspot = high complexity AND high churn. Think Eisenhower matrix: complexity is importance, churn is urgency.

### Hotspot procedure

1. **Score complexity per file.** Any static analysis metric works; a quickly generated indicator beats a perfect metric. Lines of code is good enough and language agnostic (`cloc` gives per-file LOC). Other options: radon (Python), skunk (Ruby), SonarQube. Keep the ~50 highest-scoring files.
2. **Score churn per file** from git history. 12 months is representative:

   ```sh
   git log --format=format: --name-only --since=12.month \
     | grep -v '^$' \
     | sort \
     | uniq -c \
     | sort -nr \
     | head -50
   ```

   Filter noise by appending e.g. `| grep -v '\.json$'` before sorting.
3. **Cross the two scores.** Concrete method: rank files by each metric separately, sum the two ranks per file, sort ascending (lowest sum = hottest). Then read the quadrants:
   - High complexity + high churn: refactor these first. They slow the team down daily.
   - High complexity + low churn: not a priority, unless you can anticipate upcoming work there.
   - Low complexity: ignore.

Combined-score tools: code-complexity (npm, language agnostic, uses LOC), churn_vs_complexity (Ruby), churn-php, CodeScene, Code Climate.

### Edge cases

- Missing a score for a file: omit the file, it is in a low quadrant anyway.
- Codebase abandoned for months (audit): shift the churn window to the last active period, e.g. `git log --since=16.month --until=4.month ...`.
- You know you must soon touch cold code: manually treat its churn as high, or prioritize by complexity alone for that area.

## Draw Dependency Graphs

Use when a change could ripple (you are touching a public API) and you cannot hold the dependencies in your head, or to explain a restructuring in a PR description (a before/after graph is very effective).

### Graphing procedure

1. Start from the element you must change. Add a node per relevant class/function/module.
2. Draw an arrow from each dependent to the thing it uses.
3. Stop expanding when further nodes no longer matter to your problem. The graph only needs to be relevant, not complete or pretty.
4. Mix zoom levels freely (a file node next to a method node is fine if that is what matters).

Build the graph yourself as a Mermaid diagram: it is fast, shareable in PR descriptions, and the act of building it forces you to process the structure. Avoid fully automated whole-project graph generators as a first step: they produce noise and skip the understanding-building work; they also usually cannot mix zoom levels.

### Organizing a crowded graph

Color/classify each node as Core logic vs Infrastructure. Infrastructure = code that depends on external systems or requires a special environment to run (database, HTTP, filesystem, clock, randomness, logging/stdout, framework context); Core = pure logic that runs anywhere, tests included. Rule: **anything that depends on Infrastructure is Infrastructure too.** Full treatment in [decouple.md](decouple.md). The resulting picture yields a rescue plan: invert dependencies starting at the Infrastructure leaves (e.g. "first invert the dependency on the ORM, then refactor the repository"). Expect mostly Infrastructure at first; that is normal. It does not have to be perfect, just better.

## Exploratory Refactoring

Use when you feel overwhelmed and do not have a clear picture of what the code does. Reading legacy code top to bottom is the least efficient way to learn it; interacting with it is faster.

### Exploration procedure

1. Start from a clean state (`git reset --hard`, or `git stash` if there is work in progress).
2. Bound the session: one bounded attempt (defined in SKILL.md), without the passing-build requirement since these changes are throwaway.
3. Refactor freely to answer your questions: inline functions and re-extract them differently, rename aggressively, delete branches, simplify. Ignore the compiler and the tests; you are not producing code, you are producing understanding.
4. When the budget is spent, write down what you learned and which refactorings would be worth doing for real.
5. **Throw everything away**: `git reset --hard`. This is mandatory, not optional.

### Why the revert is mandatory

Because you ignored tests and the compiler, nothing you produced is trustworthy. Keeping "just one good bit" is the trap: either you held back during exploration or you are keeping unverified changes. The value is the notes; redo the valuable refactorings afterwards, carefully and step by step ([refactor-mechanics.md](refactor-mechanics.md)).
