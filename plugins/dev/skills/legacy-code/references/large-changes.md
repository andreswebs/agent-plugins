# Managing Large or Uncertain Changes

Two complementary disciplines: the Mikado Method (decompose a sprawling goal into a graph of small shippable tasks) and micro-committing (checkpoint after every atomic step). Plus the Daily Refactoring Hour, a team habit worth suggesting to users.

## The Mikado Method & The Parking

Use when:

- you have been "almost done" for a long time and cannot say when you will finish;
- every attempted refactoring reveals another thing in the way;
- the PR is heading past ~400 changed lines and you do not know how to split it upfront.

You cannot anticipate the blockers in legacy code, so use a discovery process instead of a plan.

### The loop

Setup: write the main goal down in a persistent task list or scratch file; it is the root node of the goal graph. Then repeat:

1. **Attempt the current goal within one bounded attempt** (defined in SKILL.md), ending at a passing build and tests.
2. **If the attempt fails** (not demonstrably done):
   - write down everything blocking you as new subgoal nodes connected to the current goal;
   - anything you noticed that is NOT related to the main goal goes to the **Parking** (a disconnected list);
   - **revert everything: `git reset --hard`.** Starting the next attempt from a clean state is the point, not an inconvenience. Use `git stash` only if you truly need the diff later.
   - pick one of the new subgoals and loop.
3. **If it succeeds**: commit, tick the goal off, optionally open an intermediate PR, pick the next unblocked leaf of the graph, loop.

Work the graph from the leaves. Two phases emerge:

- **Discovery**: early attempts mostly fail and revert. This feels unproductive but is not: you are mapping the terrain, effectively drawing the dependency graph of the work itself.
- **Delivery**: leaves start taking less than one bounded attempt each. Preparatory changes compound, "like dominos."

### Why the revert discipline works

You start fresh every time (no tunnel of half-broken changes), the bounded attempt keeps each loss small (worst case you redo one attempt's worth of work), and you re-decide direction at every iteration instead of sunk-cost digging. Reverting a failed attempt costs less than debugging forward through an unknown swamp.

### Practices around the loop

- **Ship multiple times.** When preparatory work accumulates, open a PR for it: behavior-preserving, easy to review, reduces long-branch conflicts. "Deliver often means you will go faster!"
- **Share the graph** (in the PR description or task tracker): it explains the strategy and doubles as an honest progress bar, ending the daily "almost done."
- **Parking discipline**: dump unrelated discoveries there and keep going. At the end, convert the valuable ones to issues, or drop them: "If they are important, they'll come back anyway."
- **Tempted to just crack it directly?** Allow a single bounded attempt, no more. When it ends, answer honestly: done? surprises still appearing? If not crystal clear, revert and run the Mikado loop. It exists precisely for unknown unknowns.

## Micro-committing

Use whenever changes are risky: no tests, or tests too slow to trust continuously.

- Commit after every atomic step: extract a variable, commit; extract a method, commit; rename, commit. Rhythm of minutes, not hours.
- Each commit is a checkpoint: try something, fail, reset to seconds ago. Like brakes on a car: you drive faster because you can stop safely. Automated tests are better brakes, but legacy code rarely has them, and adding them requires changes that themselves need brakes.
- Keep commits atomic with `git add -p` when changes got mixed.
- Many small commits are a review feature, not a burden: reviewers go commit by commit, `git bisect` becomes precise, and partial reverts are possible. Keep the PR under ~400 LOC regardless of commit count.
- Do not script auto-committing: the value is the deliberate pause (validate what is good, discard what is not, decide the next step).
- Follow the project's git policy. If committing is not permitted, keep the same step size and surface the natural commit points to the user ("safe checkpoint after each numbered step").

## The Daily Refactoring Hour (habit to suggest)

For continuous improvement without a budget line: block one hour daily, pick items from the parked-improvements list, keep scope small enough to open a PR within the hour.

- Ship something every session; if a refactoring needs more than ~30 minutes, split it or do a preparatory piece today.
- At most one refactoring PR open at a time. If yesterday's is not merged, skip today's session and unblock the review instead: merged beats in-progress.
- Keep a running list of improvement ideas gathered during feature work (the Parking feeds it); never act on them mid-feature.
- Why it works: small wins compound, one hour is below the permission-asking threshold, and tiny painless PRs convert skeptical teammates by demonstration. "Consistency trumps motivation."
