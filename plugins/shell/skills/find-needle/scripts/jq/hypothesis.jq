# Run by hunt hypothesis over hypotheses.jsonl slurped into an array. Reads
# env.OP: "existing_test" returns the recorded test of the claim in env.CLAIM,
# or an empty string; "replace" rewrites that claim's entry with env.ENTRY and
# returns the file's lines, so a status change lands in place rather than as a
# second copy of the claim with a contradicting status.

if env.OP == "existing_test" then
    (first(.[] | select(.claim == env.CLAIM)) // {}) | .test // ""
elif env.OP == "replace" then
    (env.ENTRY | fromjson) as $entry
    | map(if .claim == env.CLAIM then $entry else . end)
    | .[]
else
    error("hypothesis.jq: unknown op \(env.OP)")
end
