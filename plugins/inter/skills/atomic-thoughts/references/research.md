# Research mode

Input: a question to answer. Output: a research plan that an independent
agent can execute cold, in the artifact pair named in `SKILL.md`. The plan
is the deliverable; the answer is not. Propose only; nothing here is
researched to completion.

## Steps

1. **Check the question is research.** If the situation alone already
   answers it, say so and stop: there is nothing to decompose. A question
   resolvable by one lookup is still research; the lookup written down is a
   leaf question with a route, not a refusal to plan.
2. **Write the answer's shape.** `contribution` states what the deliverable
   will look like, answer-equivalent to the question in `source`, without
   guessing the answer itself.
3. **Extract the givens.** Every fact the question presupposes or bounds
   the search with becomes a `statement`: from the situation with
   `source: situation`, from a named source by the extraction layer with a
   citation. A named source is anything the question points at by name: a
   URL, a path, a repository, a document. What it is is a given to extract,
   not yet an area to explore.
4. **Decompose into questions.** Each question atom is one unknown. Two to
   five atoms per decomposition round, and two to four deep along any one
   branch: deeper chains propagate errors, wider ones resolve in parallel.
   The bound is per branch, so a question that joins two branches sits
   below both and the graph's overall depth is reported, not bounded. No
   actions and no decisions among the questions: rival hypotheses are
   parallel questions, and downstream questions that depend on which
   hypothesis holds take their edge from the hypothesis question, not from
   a decision atom. Assembly work is not a question and does not belong
   here; step 8 says where it goes.
5. **Draw the edges.** A question that cannot be asked without another's
   answer depends on it; a question answerable from the givens alone
   depends on those givens and on no question. Independent questions share
   no edge; marking a dependent question independent hides its ordering
   and the plan runs it blind.
6. **Name the route on every leaf.** A leaf question's `verify` names the
   route that resolves it and the evidence standard the answer must meet:
   - from the situation: the givens already entail the answer;
   - from a source: the source is named, and the route runs the extraction
     layer on it, the result recorded with a `citation` of the passage it
     was extracted from;
   - from an experiment: stated so a stranger could run it and record what
     it showed.
   Decomposition stops when every leaf has a named route. A leaf without
   one is not done; decompose it further.
7. **Reduce.** A question the givens already answer is answered now and
   becomes a statement deriving from them. A question that restates the
   whole problem is split until each asks one narrower unknown. An
   ambiguity about the asker's intent (own it or spawn it, attach or
   migrate) is enumerated as parallel questions, never assumed.
8. **Write the final atom.** Exactly one `final`, depending on the last
   question results it assembles, whose text says how the answer is put
   together. The final is a sink: it carries no `verify` and no `plan`.
   When the answer is a set of artifacts to produce rather than a
   statement to make (diagrams, a report, tables), assembling them is
   several operations, and a final that lists them all is a compound atom
   breaking the Atomic invariant. Add one `action` that delegates the
   assembly through `plan` to a sub-plan file, under the field rules in
   `SKILL.md`, and atomize the assembly there with the planning layer, one
   action per artifact with its own `verify`; the final depends on that
   action and delivers its result. The sub-plan's `contribution` is what
   the action delivers. Research answers the question; the sub-plan builds
   what the answer is delivered as.
9. **Write the artifacts.** Run `check` to exit 0, then render with
   `markdown`: the markdown opens with the executor preamble and is what an
   independent agent consumes. Reply with the summary and paths.
