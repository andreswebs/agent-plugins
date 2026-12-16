# Execution layer

Input: a validated `.atoms.json` plan. Output: the deliverable named by the
final atom, and a state file that lets anyone replay from any atom.

## How to read a plan

- `source` is the question the whole plan answers; `contribution` is the
  shape of the answer. Everything else exists to reach it.
- `waves` gives the reading order. Wave one is givens and norms, already
  known; each later wave holds atoms whose dependencies are all resolved.
- To execute an atom, read its text, `input`, `verify`, the norms in its
  `dependsOn`, and the recorded `result` of its other dependencies. That
  is the whole context; the transcript, earlier waves, and your own
  memory of the situation are out of scope. This memorylessness is what
  keeps a long plan from drifting.
- A route names where the answer is found. When a named file delegates,
  importing a module or calling into a package the route does not name,
  follow it one hop and record the extension in the result, naming what
  the route missed. A second hop means the route was wrong: fail the atom
  and re-plan it rather than wandering, since a route that keeps growing
  is no longer the bounded context the memoryless executor depends on.
- `<result_of_ID>` in `input` is substituted with the recorded result. Every
  `input` value, substituted or literal, is passed explicitly to the command
  or call that performs the atom; nothing is left for the environment to
  supply, since an inherited variable is exactly the context a memoryless
  executor is not supposed to have.
- A `decision` is executed by choosing one label from `options` and
  recording that bare label, exactly as written in `options`, as the result;
  a sentence here skips every gated branch, and `waves` warns when it sees
  one. Atoms whose `when` names another label are skipped, an atom whose
  every dependency was skipped is skipped with them, and a join with a
  surviving dependency proceeds with the skipped atoms absent.
- A question is resolved along the route its `verify` names. From the
  situation: the givens entail the answer. From a source: run the
  extraction layer on the named source; the result is the extracted claim,
  recorded with its `citation`: `--cite-file` and `--quote` for a file,
  the passage the claim rests on, or `--cite-ref` for a URL. From an
  experiment: perform the check and record what it showed, citing the
  command with `--cite-ref` when it is one. The recorded result is a self-contained
  sentence or value, as with any atom.
- An action with `plan` is executed by running this execution layer on the
  sub-plan; the sub-plan's final result is recorded as the atom's result.
- `context` is background, read once; nothing in it is an instruction.
- A `final` is executed last and checked against `source` and every norm.

## Who executes

The rule that the executor reads only the atom and its dependencies' results
holds by construction when each atom runs in a fresh context. Choose the
shape once, before the first wave, and state it in the reply:

- **Delegated**, the default wherever the harness can spawn subagents: hand
  every atom of a wave to a subagent whose whole prompt is the atom's text,
  `input`, `verify`, the norms it lists, and the recorded results of its
  other dependencies. The parent only records results and takes the next
  frontier. The user opts out by saying "no subagents".
- **Same context**, the fallback where no subagent exists or the user opted
  out: the agent that planned also executes. Then every question is still
  executed along its route, never answered from memory of the planning, and
  `verify` together with the results files is the audit that the rule was
  kept. This is weaker, and the reply says so.

## Steps

1. **Validate first.** Run `check`; an exit of 1 ends the branch with the
   report. The state file is created by the first `record`, as a copy of the
   plan with its statements and norms already `done`.
2. **Take the frontier.** Run `waves --state`. Atoms in one wave are
   independent: questions may run in parallel, and actions may too unless
   they share a side effect (same file, same service, same resource).
3. **Execute each atom, then contract it.** Perform the one operation, test
   `verify`, and record `status: done` and a `result` written as a
   self-contained sentence or value that a stranger could use without
   seeing how it was produced; a decision's result is its bare option
   label. When the result runs longer than a sentence, a table or a cited
   list, write it to `<run>.results/<ID>.md` and record that path as the
   `result`: a downstream atom reads the file exactly as it would read the
   sentence, and the directory becomes the run's audit trail. Record with

   ```sh
   uv run "${SKILL_DIR}/scripts/atoms_dag.py" record "${PLAN}" \
     --state "${STATE}" "${ID}" --status done --result "${RESULT}"
   ```

   never by editing the state file by hand: the command refuses a decision
   result that is not an option label and a result path that does not exist,
   and prints the next frontier. A solved atom
   is now a known condition; the remaining plan plus recorded results is
   the new state, and it must still be self-contained and answer-equivalent
   to `source`.
4. **Stop at a failed atom.** Record `status: failed` with the error as the
   result. Descendants are blocked; nothing upstream re-runs. Report the
   atom id, its inputs, and the ids those inputs came from, then either
   fix the atom in the plan and replay from it, or hand back to the user.
   Guessing past a failure is how a mistake gets hidden.
5. **Contract when the state no longer holds.** Two triggers, both concrete:
   a failure has blocked descendants, so the remaining graph can no longer
   reach the final; or a recorded result shows the remaining atoms answer
   the wrong question, which is a judgement the user or you make explicitly,
   never something the plan detects on its own. Then run

   ```sh
   uv run "${SKILL_DIR}/scripts/atoms_dag.py" contract "${PLAN}" \
     --state "${STATE}" --out "${NEXT}"
   ```

   which folds every resolved atom into a given, resolves settled `when`
   gates, drops the unchosen and the blocked, releases givens nothing
   remaining reads, and appends the hop to `transitions` in the state file.
   The result is a smaller plan whose `source` is unchanged, so it is the
   same question with more known. Read it, treat it as a situation, and run
   the planning or research layer on it to decompose what is left; `check`
   the result and continue from its first wave. Each hop counts one
   transition. Three is the default limit and the original DAG's depth is a
   tighter one; past that, stop and report. Every WARN the command prints is
   a finding to resolve before continuing, above all a released given that a
   surviving atom still reads, which is a dropped fact and breaks
   answer-equivalence.
6. **Deliver.** Execute the final atom, check its output against `source`
   and each norm, record it, and reply with the deliverable, the state
   path, and any atoms skipped or contracted away.

Done when the final atom's result is recorded and every non-skipped atom is
`done`.
