# Planning layer

Input: a situation. Output: a plan whose atoms an agent who never saw this
conversation can execute cold. Propose only; nothing here runs.

## Steps

1. **Read the whole situation.** If it is a file, read it entirely. If
   solving it is one or two obvious steps, say so and answer directly: a
   DAG for a single-step query is overhead, not structure.
2. **Take the trajectory.** When the situation already contains a sequence
   (a prose plan, a runbook, a ticket list), that sequence is the
   trajectory: read it. Otherwise write, privately, the direct solution as
   a numbered list of steps, the way you would reason straight through. The
   DAG is decomposed from a trajectory, never invented cold: dependencies
   are visible in a trajectory and invisible in a blank page.
3. **Extract givens and constraints.** Every fact the situation states that
   the plan relies on becomes a `statement` with `source: situation`, or a
   citation as `source` when the situation attributes it to a document.
   Every rule the
   situation imposes becomes a `norm`, rendered as an imperative. A fact
   the plan relies on that the situation leaves open becomes a `question`;
   when assuming is clearly cheaper than asking, it becomes a `statement`
   with `source: assumption`, and the final atom re-checks it. Facts no
   atom needs (estimates, tool lists) and contingencies the plan does not
   commit to checking go to `context`; a contingency becomes a `decision`
   only when the plan commits to making that check.
4. **Atomize the trajectory.** One step becomes one atom. Split compound
   steps ("search and filter"), pull hidden choices ("if needed", "as
   appropriate") out into `decision` atoms with named `options`, and give
   every `action` a `verify` condition and, where it takes values, an
   explicit `input`. A step that is itself a bundle of operations becomes an
   action with `plan` pointing at a sub-plan file, atomized on its own.
   Done when no atom contains a second operation or an unnamed choice.
5. **Draw the edges.** For each atom list in `dependsOn` every atom whose
   text or result it needs: the givens it uses, the norms that bind it, the
   questions and decisions it reads. A scheduling order in the source is
   not a dependency; `waves` derives the schedule from the edges. Gate
   branch atoms with `when`. When the source's own ordering is cyclic or
   inconsistent, omit the edge at the weakest claim and record the break in
   that atom's `note`. Done when every `<result_of_ID>` and every fact used
   by an atom traces to an entry in its own `dependsOn`.
6. **Contract before execution.** A question answerable from the situation
   alone is answered now and becomes a statement deriving from the givens
   it used. An action with no effect on the deliverable is dropped. Every
   surviving atom is strictly simpler than the situation.
7. **Write the final atom.** Exactly one `final`, depending on the last
   atoms needed, whose text says how the deliverable is assembled. Write
   `contribution` as the shape of that deliverable; it must answer `source`.
8. **Group and calibrate.** Group atoms by phase under `group` and write a
   one-sentence conclusion per group in `groups`. Two calibrations apply:
   - A reasoning DAG (a question to answer): depth two to four and two to
     five atoms is where decomposition pays; deeper chains propagate errors.
   - A work plan (things to do): depth is the critical path and is
     reported, not bounded. The signals that matter are width (what can
     run in parallel), a `verify` on every action, and delegation to a
     sub-plan once a file passes about a dozen atoms.
9. **Write the artifacts.** Write `<run>.atoms.json`, run `check` and fix
   until it exits 0, then render `<run>.atomic.md` with the `markdown`
   command. Reply with the summary and paths.
10. **Final scan.** Re-read the situation. Every constraint is a norm, every
    stated fact the plan uses is a statement, every unknown is a question,
    everything else worth keeping is in `context`. Add omissions, re-run
    `check`, re-render.

## Markdown

The `markdown` command owns the rendered shape: one paragraph per atom with a
bold label carrying id, kind, `source`, `from ...` and `when ...`, followed by
options, sub-plan, verify and note in italics; a conclusion per group; then
the mermaid graph and the waves. A graph with questions opens with an
executor preamble stating how to work the plan, so the markdown is
consumable standalone by an agent holding only the file. The goldens under
`evals/goldens/` show the current output for a plan and for a formulation
set.
