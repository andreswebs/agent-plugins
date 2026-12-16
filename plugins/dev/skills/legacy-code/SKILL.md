---
name: legacy-code
description: Techniques to safely change, test, and refactor legacy code, meaning valuable code you are afraid to change because tests are missing or untrusted. Use when asked to refactor, add tests to, or fix bugs in an existing untested codebase, when a change keeps sprawling beyond its original scope, when code is too coupled to databases, network, clock, or logging to test, when deciding where to start paying down technical debt, when a god class or big ball of mud needs splitting, or when an urgent patch must ship without a safety net. Covers approval testing (characterization, snapshot, golden master tests), seams, decoupling core from infrastructure, incremental refactoring, the Mikado method, wrap and sprout, and progressive naming.
---

# Legacy Code First Aid Kit

Legacy code is valuable code you are afraid to change: no tests (or untrusted ones), no docs, original authors gone, short deadlines. The goal of every technique here is to make your change AND leave the code better, without risking the deadline. It does not have to be perfect, just better.

## Core principles (apply on every task)

1. **What the code does matters more than what it should do.** Other code and people may depend on current behavior, bugs included. Capture existing behavior in tests before changing it.
2. **Refactoring changes structure, never behavior.** First make the change easy (refactor), then make the easy change (the fix or feature). Never mix the two in the same step, commit, or PR.
3. **Keep the code working at all times.** Take the smallest step that keeps everything compiling and passing. After each atomic step, checkpoint (commit if the project workflow permits, otherwise offer the user a commit point).
4. **Safety in making changes trumps perfect code design.** It is fine to alter production code purely to make it testable (extra parameter, protected method, injected dependency). Treat these as temporary shims to remove as you refactor.
5. **Don't change code you don't need to change.** Refactor only what stands in the way of the current change. Park everything else (note it, move on). If it is important, it will come back.
6. **When a bounded attempt fails, revert and decompose.** Do not push through a tunnel of half-broken changes. `git reset --hard` (or stash), list what blocked you as subgoals, and attack a subgoal instead.

## Decision map

Pick the row that matches the situation, then read the listed reference before acting.

| Situation                                                                                     | Technique                                                                      | Read                                                                 |
| --------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ | -------------------------------------------------------------------- |
| Unfamiliar code, no clear picture of what it does                                             | Exploratory Refactoring, Dependency Graphs                                     | [references/orient.md](references/orient.md)                         |
| Asked where to start on tech debt / what to refactor first                                    | Identify Hotspots (complexity x churn)                                         | [references/orient.md](references/orient.md)                         |
| Must change untested code                                                                     | Approval Testing to build a safety net first                                   | [references/characterize.md](references/characterize.md)             |
| Code cannot run in a test (DB, network, logging, clock, randomness)                           | Subclass & Override to create a seam                                           | [references/characterize.md](references/characterize.md)             |
| Code needs decoupling from DB/IO/framework (before or after tests), god class needs splitting | Decouple Core from Infrastructure, Move Function to Delegate                   | [references/decouple.md](references/decouple.md)                     |
| Executing any refactoring (rename, extract, signature change, moves, naming)                  | Rename/Extract/Inline, Incremental Refactorings, Proximity, Progressive Naming | [references/refactor-mechanics.md](references/refactor-mechanics.md) |
| Change keeps sprawling, "almost done" for a long time, PR would be huge                       | Mikado Method, Parking, micro-committing                                       | [references/large-changes.md](references/large-changes.md)           |
| Urgent patch, genuinely no time to add tests                                                  | Wrap & Sprout (and Strangler Fig bubble)                                       | [references/quick-patches.md](references/quick-patches.md)           |

## Standard workflow for changing untested legacy code

1. **Orient** only as much as the change requires: sketch a dependency graph of the affected area, mark what is Infrastructure vs Core ([references/orient.md](references/orient.md)).
2. **Build a safety net**: get the code executing in tests (create seams for side effects), snapshot current behavior, use coverage plus deliberate mistakes to prove the net catches changes ([references/characterize.md](references/characterize.md)).
3. **Refactor to make the change easy**, in small behavior-preserving steps with a checkpoint after each ([references/refactor-mechanics.md](references/refactor-mechanics.md)).
4. **Make the easy change.** Approval tests will fail; verify the diff is exactly the intended behavior change, then re-approve deliberately.
5. **Improve design only as far as the task needs** (dependency inversion, delegates, composition root), then stop ([references/decouple.md](references/decouple.md)).

Prefer building the safety net even under time pressure. Fall back to Wrap & Sprout ([references/quick-patches.md](references/quick-patches.md)) only when it is infeasible: concretely, after two failed bounded attempts to get the code executing in a test, or when the user explicitly rules out test work. If any step keeps uncovering new blockers, switch to the Mikado Method ([references/large-changes.md](references/large-changes.md)).

## Execution rules

- **Bounded attempt** (the unit of work used throughout the references): one goal, roughly 5 files or 50 edited lines at most, ending at a passing build and tests. If the goal is not demonstrably done by then, revert (`git reset --hard`, or stash if the diff has value) and decompose per the Mikado Method instead of continuing to dig.
- **Refactoring safety**: prefer language-server or IDE refactoring commands (rename, extract, inline, move, change signature) when the environment exposes them; they are safe even without tests. Every manual text edit is a risky step: after each one, verify with the compiler or typechecker, the test suite, and a grep for all references to what changed. When a refactoring cannot be verified in one safe move, use the Incremental Refactorings recipe instead of a big edit.
- **Checkpointing**: after every atomic step (one extract, one rename, one migrated call site), checkpoint. Commit if the project's git policy permits; otherwise keep the same step size and tell the user where the natural commit points are.
- **Throwaway exploration**: sessions that ignore the compiler and tests to build understanding must end with a full revert; keep only written notes.
