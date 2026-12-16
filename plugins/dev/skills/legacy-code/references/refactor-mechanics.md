# Safe Refactoring Mechanics

Refactoring (Fowler): "a change made to the internal structure of software to make it easier to understand and cheaper to modify without changing its observable behavior." You may refactor then fix a bug; you never do both in one step. Kent Beck's order: **first make the change easy (refactor), then make the easy change.**

## The 3 core refactorings: Rename, Extract, Inline

These three are the pillars of every bigger move (they appear inside Subclass & Override, Move Function to Delegate, Wrap & Sprout, Progressive Naming).

- Use language-server or IDE refactoring commands whenever the environment exposes them: automated refactorings are fast and safe **even without tests**, which is exactly what untested legacy code needs.
- Without automation, treat each rename/extract/inline as a mini incremental refactoring. After each one: compile/typecheck, run tests if they exist, and grep the whole project for stale references (old name, changed signature). Then checkpoint.
- **Inline is underrated.** Existing functions often provide no useful abstraction; inline them, then extract better ones. Extract followed by Inline returns the exact original code, which gives a safety proof trick: after a manual mechanical edit, apply the inverse operation and check you get the original code back, then revert the proof.

## Incremental Refactorings

Use for any refactoring your tooling cannot automate (signature changes, moves, splits), or whenever you cannot predict how long the full change takes and must be able to stop and ship at any moment.

Shape: **duplicate what works, adapt the copy, migrate consumers one by one, delete the original.** The code keeps working the whole time.

Example, changing a function signature safely (each step ends at a safe checkpoint):

1. **Extract the whole body into a new function**; the original becomes a one-line proxy calling it. Give the new function a temporary name that is obviously wrong and trivially greppable (`didPlayerWin__NEW`).
2. **Change the new function's signature freely.** It has exactly one caller (the proxy), no matter how many clients the original has.
3. **Migrate call sites one by one** from `didPlayerWin()` to `didPlayerWin__NEW(currentPlayer)`. Each migrated client is a checkpoint; you can stop and ship mid-migration.
4. **Delete the now-unused proxy.**
5. **Rename the new function back** to the original name (automated rename, or safe find-and-replace thanks to the unique ugly name).

Rules of thumb:

- If you took a bigger step and broke something, do not debug forward: revert and redo with smaller steps.
- Mid-refactoring code looks worse (duplication, half-migrated clients). That is the price of being able to stop at any time. For a long-running effort, a `REFACTORING.md` documenting the end goal and decisions keeps reviewers on board.
- Refactor only what your change needs. Anything else is a distraction: note it and move on.

## Proximity Refactoring

Regroup things that are used together: statements within a function, functions within a file, methods within a class. Declaration a thousand lines away from its only use is a cheap, useful fix. Grouping creates chunks, chunks enable Extract Function, and chunked code reads far faster.

- Principle: **what changes together should be kept close together.** This also applies to duplicated code that must evolve in sync: keep the copies adjacent so none is forgotten.
- Safety: sliding statements is safe as long as no hidden mutation happens between the two chunks you move past each other. Reordering statements inside a function without tests is the risky variant; prefer having tests first there.
- Ship pure-move refactorings as their own preparatory PR: nothing changed but ordering, so review is fast, and your later behavior diff stays clean.
- Noticed mid-task? If your current change is small (< 100 LOC), slide anyway and note "moved only, no change" for reviewers. Otherwise park it.
- History can reveal invisible coupling: files that always change in the same commits (code-maat computes this) are candidates for regrouping at the architecture level.

## Progressive Naming

Naming is a process, not a single decision. **If a good name is not immediately obvious, do not block the extraction: start the ladder and climb it as understanding grows.**

1. **Obvious nonsense**: `appleSauce()`, `nonsenseName()`. Intentionally silly so no one mistakes it for a real name.
2. **Honest**: says what you know, admits what you do not: `getResponseAndProbablyMonitorCall()`, `updatePlayerPlaceUnderSomeCondition()`.
3. **Completely honest**: lists everything it does, however long: `updatePlayerPlaceAndPutThemBackAtBeginningIfOverBoardLimit()`.
4. **Does the right thing**: the long honest name exposes that it does too much; split it (Extract Function) into `updatePlayerPlace()` + `putPlayerBackwardIfOverBoardLimit()`.
5. **Intention-revealing**: abstract away implementation details: `movePlayerOnBoard(player, roll)`.
6. **Domain abstraction**: the concept emerges with domain understanding: `player.move(roll)`.

Rules:

- **A nonsense name beats a misleading name.** The worst names look plausible but lie (a "getter" that mutates, an innocent name hiding a third-party call). `appleSauce()` at least tells the truth about being unnamed.
- You may stop at any step and may skip steps when you already have context.
- Keep nonsense names short-lived: fine in intermediate commits, but climb at least to an honest name before opening a PR.
- A very long honest name that reviewers reject is not a naming problem: it is a spotlight on a function doing too much. Do not hide the symptom with a vague name; split the function instead. If a clean abstraction refuses to appear, Infrastructure is probably tangled with Core ([decouple.md](decouple.md)).
