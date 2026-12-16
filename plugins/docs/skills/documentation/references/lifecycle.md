# Working on a document that already exists

Drafting is only the first thing that happens to a document. It then gets
promoted, moved, copied, generalised and eventually retired, and each of those is
a distinct piece of work with its own failure modes. Classification does not
change during any of them: a how-to that moves is still a how-to. What changes is
who reads it.

## Promoting or relocating

Promotion is publication. A document moving from a scratch directory into a
tracked tree, from a team wiki into a public site, or from a draft into a
handbook, gains readers who were not there when it was written and who cannot ask
the author what was meant.

Re-run the purity check and the review against the new audience rather than the
old one. Both steps are cheap on a finished document and both find things, because
the draft was checked against a reader who no longer represents the readership.

Then read every default, example and placeholder again as **advice to a
stranger**. This is the move that has nothing to do with type, which is why the
type-driven checks miss it. A path that was a convenience while one person used
the document becomes an instruction once it is published, and an instruction that
was harmless in context can be actively wrong out of it: a scratch location that
happens to sit inside a repository, a hostname only one machine resolves, a
credential shortcut that assumed a trusted network. Ask what each one tells a
reader you have never met, and change what does not survive the question.

Check that nothing in the document points somewhere the new readers cannot reach.
A reference to a file, ticket or directory that the old audience had and the new
audience does not is now a dead end, even though the link still resolves for you.

## Writing a generic version

**Explanation is portable; reference is local.** That is the whole shape of the
job, and it is a prediction the framework makes rather than a rule of thumb.

Explanation earns its portability by dealing in reasons, trade-offs and
mechanism, none of which belong to one deployment. Expect most of an explanation
block to survive genericising nearly word for word, and be suspicious when a
paragraph does not, because a reason that only holds for one installation is
usually a fact wearing a reason's clothes.

Reference is where the local facts concentrate, because reference is led by the
thing it describes. Versions, sizes, hostnames, measured timings, container names
and counts all live here, and all of them either become parameters or leave.
Genericising is therefore mostly a reference-block exercise, and the reference
block of a generic document is usually *larger* than its specific parent's: the
particular facts that one deployment could state outright become tables of
options, limits and failure modes that a reader must map onto their own system.

How-to blocks sit between the two. The steps survive; the values inside them
become named parameters, declared once where the reader can set them.

A generic document keeps every finding that came from the specific one. A hazard
discovered in one deployment is usually a property of the tool, and dropping it
because it was discovered locally is how the same afternoon gets lost twice.

## Placing it

Covered by the workflow's final step, and worth the same care on a moved document
as on a new one. Relocation breaks the links that made the document findable, and
a document nobody links to is one nobody reads.

Link in both directions when a document has a natural sibling: a companion beside
a plan, a runbook beside the spec that calls for it. A one-way link is found only
by the reader who already knew where to start.
