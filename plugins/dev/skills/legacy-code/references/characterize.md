# Getting Untested Code Under Tests

Two techniques that work together: Approval Testing (capture current behavior as snapshots) and Subclass & Override (create a seam so code with side effects can run in tests at all).

Approval Testing = Characterization Tests (Feathers) = Golden Master = Snapshot Tests (Jest). Same technique; most library resources live under "Approval Tests" (approvaltests.com, available for JS, Java, C#, Python, Ruby, PHP, C++, Lua...). Jest's built-in snapshots also work.

Principle: with legacy code, **what it does is more important than what it should do**. Capture existing behavior, bugs included, before changing anything. Approval tests sit in the sweet spot between micro unit tests (require redesigning untestable code, couple to implementation details) and E2E tests (slow, flaky, heavy setup). You do not need to understand the code first: vary the inputs, capture the outputs.

## The Approval Testing recipe

1. **Execute the code from a test file.** If you cannot even instantiate or call it (database, network, framework context), first create a seam (Subclass & Override below) or decouple the blocking dependency ([decouple.md](decouple.md)). Existing tests that only assert the code loads can be deleted once real tests exist; they served their purpose.
2. **Get a stringified output.** In order of preference:
   - the returned value, serialized;
   - captured stdout/log output (via the seam, not by stubbing globals);
   - the whole object/instance serialized as JSON;
   - an injected optional tracker parameter for behavior invisible from outside (see below).
3. **Snapshot it** (`this.verify(output)`, `verifyJSON`, `toMatchSnapshot()`...). The first run fails by design: nothing is approved yet. Review the received output carefully (you may learn something surprising), then approve it. Commit the `.approved` files with the tests; gitignore the transient files (`*.received.*`).
4. **Use code coverage to find missing inputs.** Add tests varying inputs and setup until the code you intend to change is covered. Heavy overlap between tests is fine: "It's pretty much like painting a wall by throwing buckets of paint at it. It's overkill, but it's fast and works for the most part."
5. **Introduce obvious mistakes to verify the covered code is actually tested.** Comment out a covered line, run the tests, expect a failure. If nothing fails, the net has a hole: add a test exercising that line (find an input or observable output related to it), approve, then re-check with the same mistake. Revert every mistake.

The code is now safe to refactor. Later, when you make the intended behavior change, the approval tests will fail: check the diff is exactly the intended change, then re-approve deliberately.

## Keeping snapshots stable and readable

- **Tests fail on every run without code changes**: unstable data in the output (dates, UUIDs, randomness). Use a **Scrubber** to replace unstable values with constants (`"id": "**Scrubbed-ID**"`). Tracking scrubbers assign indexed tokens (`Scrubbed-ID-1`, `Scrubbed-ID-2`) so identity relationships stay visible.
- **Approved output is hard to read**: write a **Printer**, a function that converts the raw output into a human-readable representation (e.g. a formatted receipt instead of a JSON dump). Refine the printer as you learn what matters. Readable snapshots are what make these tests pleasant to work with.

## Tracker parameter for hidden side effects

When interesting behavior is not reflected in any return value or output, inject a beacon:

```js
// before: this.add = function (playerName) { ... }
this.add = function (playerName, track = () => {}) {
  // ...
  track(places);
  track(purses);
};
```

The noop default keeps production behavior unchanged; tests pass a `track` that records `JSON.stringify` of everything it receives and snapshot that. This is a temporary shim: "If adding a parameter to a function allows you to quickly get it under tests, so you can change it safely and make it easier to test, then just do it!" Remove it progressively as you refactor.

## Subclass & Override

Use when side effects block testing: database calls, third-party calls, logging, anything needing a special environment. It creates a **Seam**: "a place to alter program behavior, without changing the code" (Working Effectively with Legacy Code).

### Procedure (safe even without tests)

1. **Extract the side effect into a dedicated method, as close to the Infrastructure call as possible.** Leave the business logic (message building, condition logic) behind; extract only the actual `console.log(...)` / query / HTTP call. Sequence that keeps every step safe:
   - Extract Variable on the call's argument, Extract Method on the call, Inline Variable back.
   - For further identical calls, replace them manually with the new method, then prove the edit safe by applying the inverse operation (inlining the method call reproduces the original code exactly), and revert the proof step.
2. **Widen visibility slightly**: make the method `protected` (expose a little, not too much).
3. **In the test file, subclass the class** and override only the problematic method:

   ```ts
   class TestableGame extends Game {
     protected log(message: string): void {} // shunt the side effect
   }
   ```

   For a database read, the override returns a fake value convenient for the test. Test `TestableGame` instead of `Game`; business logic is untouched.
4. **Write approval tests against the testable subclass** (recipe above).

### Rules and variations

- **Do not stub or monkey-patch globals** (`sinon.stub(console, "log")` and friends), even though it looks quicker. Four problems, worst last: the reference may not be reachable; you disable the tool for everything including your own test debugging; forgotten restores leak into other tests; and the test becomes coupled to implementation details, so changing the logging strategy breaks tests and solidifies today's implementation.
- **To assert that the side effect happened** (logging is behavior too): have the override record calls into a public array on the testable subclass and assert/snapshot it, or use a spy library if convenient.
- **Functions instead of classes**: inject the dependency as a parameter with a default so no client changes: `function add(name, log = logWithConsole)`. Tests pass a noop: `const addWithoutLog = (name) => add(name, noop)`. When several functions share the collaborator, use a factory function (`createGame(log)` returning the API) or partial application.
- **One testable subclass per test.** If many `TestableX` classes accumulate, study how they differ: each override cluster reveals a distinct responsibility. That insight feeds Move Function to Delegate ([decouple.md](decouple.md)), after which the testable classes progressively disappear.
- Changing production code for the sake of testing is fine: **safety in making changes trumps perfect code design.** This is a stepping stone, not the end state.
