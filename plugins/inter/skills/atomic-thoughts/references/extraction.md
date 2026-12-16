# Extraction layer

Input: a text (pasted, file, or PDF). Output: its formulation set, the norms
and statements it asserts in its own voice or attributes to sources, plus the
derivation edges between them. This is decomposition, not summarization: what
the text argues and what it cites sit in one graph.

## Edges

- Record only the edges the text asserts or clearly implies. A derived norm
  typically needs a parent norm plus a parent statement.
- When the text argues in a circle, omit the closing edge and record the
  break in that atom's `note`.

## Text

- Compress each formulation into one sentence. If the original says "6:1
  ratio between herbaceous and tree species", do not write "more herbaceous
  species than trees".
- Write atoms, group names, and conclusions in the text's own language
  unless the user asks otherwise.
- `contribution` scales with the text: one sentence for a short text, up to
  one sentence per major thesis for a long one.

## Sources

- `source` on an atom is the cited origin (`Author Year`, `Author, Title`);
  omit it for the text's own voice.
- Self-citations count; label them as the author's prior work.
- Non-bibliographic footnotes (funding, acknowledgments) are not sources.
- Unnamed but attributed sources are allowed; label descriptively (`unnamed
  Norwegian survey`).
- A citation used as a mere marker or in a canon-list (a date-stamp
  reference, a roll call of names) is flagged, not turned into a claim: the
  atom's text reads `[ambiguous: cited only as ...]`.
- Non-standard formats (footnote marks, `[1]`, author-only) are sources too.
  Resolve "ibid." and "op. cit." to the most recent full citation.
- The same source cited for several distinct claims yields one atom per
  claim.
- No citations at all is fine: the graph simply has no `source` fields.
- Diagrams and figures carrying formulations are content; extract their
  atoms like any prose.

## Steps

1. **Read the entire text**, figures included. Collect the text's own
   formulations and every reference to an external source before writing
   anything.
2. **Compress and classify** each formulation into a single sentence, norm
   or statement, with `source` attached when attributed.
3. **Write `contribution`**: what this text argues, not what it cites.
4. **Record the edges** per the rules above.
5. **Group thematically** under `group`, with a one-sentence conclusion per
   group in `groups`.
6. **Write the artifacts.** Write `<run>.atoms.json`, run `check` and fix
   until it exits 0, then render `<run>.atomic.md` with the `markdown`
   command. Reply with the summary and the paths.
7. **Final scan.** Re-read the original to confirm no formulation was
   missed. Add omissions, re-run `check`, re-render.

Done when every formulation in the text, own voice or attributed, is one
atom, and every edge in the graph is one the text asserts.

## Follow-up: elaborate on an atom or source

When the user asks to elaborate on an atom id or a source:

1. Quote the exact passage or passages the atom came from.
2. Add two or three bullets of context from your own knowledge about that
   source or idea.
3. Add two or three bullets of follow-up questions worth investigating.
