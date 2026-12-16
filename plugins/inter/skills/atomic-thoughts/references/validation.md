# Validation layer

Input: an `.atoms.json` plan. Output: a report, and a corrected plan only
when the user asks for one. Validation sits between planner and executor:
it is the only layer that reads the whole plan at once.

For a formulation set (no plan kinds) the bar is Atomic, Faithful edges,
Faithful text, and DAG, plus the source rules in `references/extraction.md`;
the plan-only bullets below and the graph judgement in step 3 do not apply.

## Steps

1. **Run `check`.** Every ERROR is a finding; every WARN is a finding until
   you have read the atom and can say why it is fine. Sub-plans referenced
   by `plan` are checked through the same command; their findings carry the
   delegating atom's id.
2. **Judge each atom against the invariants**, in the plan's own order,
   recording findings by atom id:
   - Atomic: a second verb, an "and", a "then", or an "if" inside an
     action or question means a split or a missing decision.
   - Self-contained: read only the atom and its `dependsOn`; if solving it
     needs anything else, name the missing edge or the missing statement.
   - Explicit inputs: every parameter the text implies is in `input` or
     named in the text.
   - Verifiable: the `verify` condition is observable and specific to this
     atom; "works correctly" verifies nothing.
   - Reduced: an atom that restates the situation, or that could not be
     finished without solving the whole problem, is not an atom.
   - Faithful edges: a dependency the atom never uses is noise; a fact or
     result the atom uses without an edge is a hidden dependency. Both are
     findings.
   - Norms: every action a norm binds lists that norm; a norm no action
     lists is either dead or missing edges.
   - Delegation: an action with `plan` has a sub-plan whose `contribution`
     is what this atom must deliver; a mismatch is a finding.
   - Context: an entry in `context` that an atom actually relies on is a
     missing statement; a `note` explains a deviation the graph shows.
3. **Judge the graph.** The final atom, given only its dependencies'
   results, answers `source`; `contribution` describes that answer.
   Decisions cover their options: every option label leads somewhere, and
   the final is reachable on every branch. Wave width and depth from
   `check` are in the paying range or the report says why not.
4. **Write `<run>.validation.md`**: verdict first (`valid`,
   `valid with warnings`, `invalid`), then findings grouped by atom id,
   each with the invariant broken and the concrete fix, then graph-level
   findings. Reply with the verdict, the count of findings, and the path.
5. **Corrected plan**, only when asked: write `<run>.v2.atoms.json` with the
   same `run`, today's `recorded_at`, the next `revision`, every surviving
   id unchanged, fresh
   ids for new atoms, and dropped ids added to `retired`; run `check` to
   exit 0, and list what changed by atom id.

Done when every atom has been read against every invariant and the report
names each atom that failed one. A plan with zero findings is reported as
such, and invented findings are worse than none.
