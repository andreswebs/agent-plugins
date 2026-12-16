# Urgent Changes Without a Safety Net: Wrap & Sprout

Use only when there is genuinely no time to build a safety net with Approval Testing and Subclass & Override ([characterize.md](characterize.md)). The gist (from Michael Feathers): **write the new code somewhere else, make minimal changes to existing code.** The new code is greenfield and fully testable; the untouched legacy code cannot break from what you did not change.

Trade-off to state up front: this does not improve the legacy code and adds moving parts. It keeps things from getting worse; it does not make them better. Prefer in-place progressive refactoring when time allows.

## Choosing between the two

- New behavior happens **before or after** existing code: **Wrap**.
- New behavior must happen **in the middle** of existing code: **Sprout** (usually less work, no extraction needed).

## The Wrap technique

1. If the code to wrap is not already a function, extract it first (automated Extract Function).
2. Create a new function that simply forwards the call. A nonsense name is fine at this point (Progressive Naming, [refactor-mechanics.md](refactor-mechanics.md)).
3. Point the legacy call site at the wrapper (behavior unchanged).
4. Rename to express intent:
   - wrapped function was public and all clients want the new behavior: wrapper takes the original name (`roll()`), original becomes `rollWithoutPenaltyCount()`;
   - some clients still need the plain version: keep its name, give the wrapper an honest name (`playerDoesntGetOutPenaltyAndCount()`).
5. Implement the new behavior before/after the forwarded call inside the wrapper, writing the test first. To test without triggering legacy side effects: make the wrapper public and the wrapped function protected; in the test file, subclass the legacy class and override the wrapped function with a noop or a fake return value (a shunt); test the subclass. Full seam technique in [characterize.md](characterize.md), but the above is enough to execute under time pressure.

Class-level variant: a **decorator**. `WithPenaltyTracker` takes a `Game` in its constructor, forwards the API to it, and adds behavior around the forwarded calls. Clients change one line: `new WithPenaltyTracker(new Game())`.

Functional variant: the wrapper receives the wrappee as a parameter and forwards to it; tests pass a fake wrappee.

## The Sprout technique

1. Implement the new behavior in a brand-new function, or better, a **new class** (`PenaltyBoxTracker`): it costs barely more, keeps an irrelevant public method off the legacy class, and gives the new logic a clean home.
2. Test-drive it in isolation; it has no legacy baggage.
3. Make the minimal insertion into legacy code: instantiate the new object and add a single call at the exact point where the behavior belongs (`this.penaltyBoxTracker.trackPlayer(this.currentPlayer)`).

Functional variant: new function taking all the arguments it needs; call it from the insertion point.

"This doesn't make the existing code better, but it doesn't make it worse. It's also safer to do, and it's faster than trying to do the change without automated tests."

## Strategic use: the bubble (Strangler Fig on a class)

Sprouted classes can be used deliberately to fade out a God Class: treat the new class as a **bubble** of redesigned, tested code (possibly its own folder). Every migrated behavior moves into the bubble properly tested; everything not yet migrated is forwarded to the legacy code, which the bubble progressively replaces. This is the Strangler Fig pattern applied below the architecture level; a progressive rewrite, not a big-bang one.

Failure mode to guard against: a half-done parallel version whose initiators left, leaving behavior split across two entities with no explanation. Checklist before starting:

- target **one** God Class, not a general rewrite;
- get explicit team agreement, and **capture the decision in an ADR**;
- move behavior into the bubble every time a change touches the God Class;
- schedule downtime migration for the parts no change ever touches.

The author's own preference: reserve Wrap & Sprout for when refactoring the existing design is truly too much work, and default to the progressive in-place techniques the rest of this skill describes.
