# Decouple Core from Infrastructure

The book calls this "the single recipe you really need to regain control of a legacy codebase. Most of the other techniques are simply different ways to achieve the same result."

## Definitions

**Infrastructure** code matches at least one of (Matthias Noback's definition):

- it depends on external systems, or
- it requires a special environment to run.

Usual suspects: database calls, remote/HTTP calls, file system, system clock (dates), randomness (uses the clock), system I/O (logging, stdout), anything executed inside a framework, CLI, or production environment context.

**Core** logic is everything else: pure logic that runs anywhere, tests included. Key rule: **code that depends on Infrastructure is Infrastructure too.** Goal: **maximize the amount of Core logic**; you are not removing complexity (the app still needs a database), you are organizing it so the parts you control are easy to change and test.

Detection heuristics:

- look at imports and globals;
- try writing a test without mocking anything: whatever complains (missing DB, unreachable host) is Infrastructure. "Use tests as a canary." Disabling network access while running tests is an effective hunt.

## The four steps

1. **Identify the smallest Infrastructure bits** (e.g. just the `console.log` and `Math.random` calls, not the functions containing them).
2. **Extract each bit into its own function/method.** This is the risky step (no tests yet): use automated refactorings or verify each mechanical edit ([refactor-mechanics.md](refactor-mechanics.md)). The extracted function is a Seam you can alter in tests.
3. **Invert the dependency.**
   - Typed languages: introduce an interface. **The interface belongs to Core; the implementation is Infrastructure** (`InvoicePrinter -> Printer` interface, implemented by `PrinterUsingConsole`).
   - Dynamic languages: the interface is implicit. Functional style: inject the function as a parameter (`printOwing(print, invoice)`). OO style: inject a collaborator via the constructor.
4. **Compose Core and Infrastructure in one place: the Composition Root.** Do not thread `print` through every intermediate caller. Build the object graph in a single file and export configured instances:

   ```ts
   export const game = new Game(new ConsoleLogger(), new SentryErrorReporter());
   ```

   Functional equivalent: partial application (`export const printOwingToConsole = (invoice) => printOwing(printInConsole, invoice)`). The composition root is also where implementations are chosen per environment: real adapters in production, in-memory fakes in tests.

Migration can be gradual: give injected parameters a default equal to the current behavior (`logger: Logger = new ConsoleLogger()`) so no client changes; migrate clients one by one ("tackle 2 clients now and the remaining 3 in a month, no problem"); when all clients inject, remove the default so Core no longer imports the Infrastructure class at all.

## Move Function to Delegate

Use after Subclass & Override ([characterize.md](characterize.md)) gave you tests. It converts the insight "this overridden method is a distinct responsibility" into real design improvement. Division of labor: Subclass & Override detects Infrastructure and gets tests; Move Function to Delegate decouples for good.

Starting point: `Game` with a `protected log()` calling `console.log`, and a `TestableGame` overriding `log()` with a noop.

1. **Create the interface you want** (always safe in any codebase): `interface Logger { log(message: string): void }`. Model it on what you extracted; resist improving the signature now, refactor it later. In dynamic languages the interface stays implicit.
2. **Create a class implementing it.** If no good name arrives within seconds, use an obviously absurd placeholder (`NonsenseLogger`); rename in step 3.4. See Progressive Naming in [refactor-mechanics.md](refactor-mechanics.md).
3. **Move Function** (use an automated refactoring command if available; otherwise verify each sub-step per the execution rules in SKILL.md):
   1. instantiate the delegate as a private attribute: `private logger: Logger = new SomeLogger()`;
   2. copy the moved behavior into the delegate;
   3. replace the original body with a call to the delegate (`this.logger.log(message)`), the riskiest edit, kept minimal and mechanical;
   4. rename the class after what it does (`ConsoleLogger`);
   5. inject via constructor with a default preserving behavior: `constructor(private logger: Logger = new ConsoleLogger())`.

   The dependency between Core (`Game`) and Infrastructure (`ConsoleLogger`) is now inverted.
4. **Iterate with the testable class:** create `NoopLogger implements Logger`; make the constructor parameter `protected`; have `TestableGame` call `super(new NoopLogger())`; the `log()` override in `Game` and `TestableGame` now have identical bodies, so delete the override. Tests must keep passing throughout. Make `log()` private again.
5. **Further cleanup:** let each test inject its own logger (`new Game(logger)`). The testable class becomes a deletable middle man. Keep it only if it earns its place as a single injection point or a home for test-only helpers; in JS/TS a factory function (`createGame(logger = new NoopLogger())`) does the same with less ceremony.

No test covers the moved `log()` itself? Usually acceptable: the scope is a few lines and most steps were safe. Optionally write one integration test (spy on the real side effect) and move it along with the function. "It's better to have a small blind spot here than being completely blind on the overall application code."

Functional codebases: you already have the pieces from the seam work (isolated `logWithConsole`, injected `log` parameter, `noop` in tests). Going further means moving `logWithConsole` into its own Infrastructure file and using a factory function or partial application (curried functions with data last, or `add.bind(null, logWithConsole)`) when several functions share the collaborator. "It's not about classes or functions. It's about decoupling the Core logic from the Infrastructure effects so you can test the logic in isolation and swap the Infrastructure implementation at will."

## When to invert, when not to

Indirection has a cost: what runs is no longer directly in front of you. Rule: **an inverted dependency should bring more value than it costs.** Ask whether different implementations benefit you.

- Dependencies on Infrastructure almost always qualify: testability, swappable implementations, and Core and Infrastructure change at different rates.
- Useless-interface canary: if you cannot find a distinguishing name for the implementation (`InvoicePrinter implements IInvoicePrinter`), you probably do not need the interface.
- Naming convention: name the interface after the role (`Logger`) and implementations after what they bring (`ConsoleLogger`, `LoggerUsingLogEntries`), rather than `ILogger`.

Expect the code to look worse before it looks better: inverting dependencies in a God Class surfaces its many responsibilities as many parameters. That visibility is the point; refactorings compound until concepts become obvious and the class can be split. Priority order stays: first stop the bleed (tests), then improve design.
