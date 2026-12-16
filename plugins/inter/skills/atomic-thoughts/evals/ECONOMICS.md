# Eval economics

What each tier cost to build and
run, and what it actually caught.

| tier                                | cases | cost per run   | real defects caught                             |
| ----------------------------------- | ----- | -------------- | ----------------------------------------------- |
| goldens                             | 24    | free, no model | 4 script defects                                |
| routing and triggering              | 17    | about $1.20    | 2 skill defects                                 |
| seeded defects (sharp and baseline) | 19    | about $25      | 1 discriminating case                           |
| field test on a real task           | 1     | one real task  | 1 contradiction, 5 wrong rules, 6 confirmations |

## What that buys

**Run on every change**: goldens, routing, triggering. Together they cost
about a dollar and roughly two minutes, and they have caught every regression
worth catching so far.

**Run on model or schema changes only**: the baseline suite, and prefer a
cheap model (`--suite baseline --model haiku`). It measures the floor, not
this skill.

**Prefer a field test to a new seeded defect.** One recorded run against a
real question produced more actionable findings than nineteen seeded defects
at twenty times the price, and it was the only method that identified which
instructions are load-bearing rather than which are merely correct.

## The trap worth remembering

Seeded defects here measure the model, not the skill. Both the blunt corpus
and a rewrite aimed squarely at rules only this skill states came back with
almost every seeded atom found in the without-skill arm too. A capable model
reading a well-formed graph infers what `verify`, `dependsOn` and `context`
mean without being told.

Two rules follow.

**Always run the without-skill arm.** A case that passes in both arms is
measuring the model. Without that arm you cannot tell.

**Do not tune the grader until a difference appears.** The scoring rule here
was adjusted twice on good-faith reasoning, and measured discrimination fell
each time, from three cases to one. That direction of travel was the answer,
not a signal to keep adjusting.

## Chain cases

A `chain` case grades an ordered list of references, so it can lock a run
that crosses branches (plan, then execute). It keeps its tools and runs until
the last expected reference is read, so one case costs a plan's worth of
turns rather than a probe's. Run chain cases when `## Branch` or a reference
hand-off changes, not on every edit. No cost figure yet: the first case was
added from a field test and has not been run.
