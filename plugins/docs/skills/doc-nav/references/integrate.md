# Integrate a reviewed candidate

Runs on its own, in a later session, once a human has reviewed a candidate and
asks to integrate it. Inputs: the candidate, and the prior guide it
was built from.

1. Copy the candidate to `<platform>-docs-nav/SKILL.md` in the skills directory
   the human names, then edit that copy in place.
2. Delete the `## Changes since` block. Integration is what that block exists
   to be consumed by.
3. List the prior guide's headings against the candidate's and hand-carry the
   difference. A candidate is template-shaped, so it is missing whatever the
   template has no slot for.
4. Re-verify any carried prose that makes a concrete factual claim, such as a
   worked example's answer, a UI path or a default. Newly discovered
   affordances often make this cheap, and carried prose is exactly where a
   guide goes stale without anything looking wrong.
5. Add an `Integrated <date> from <sources>` line to the provenance block.
6. Set `name:` to match the directory, and check the integrated guide validates.

Done when the integrated guide validates, no `## Changes since` block or template
placeholder remains, and every prior heading is present or deliberately
dropped.
