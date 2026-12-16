---
name: documentation
description: >
  Create, review, or improve technical documentation using the Diátaxis
  framework. Use when writing READMEs, user guides, API docs, tutorials,
  how-to guides, reference material, or explanations; when one document has to
  cover several of those at once; or when restructuring existing documentation
  to better serve different user needs, even if the user doesn't explicitly
  mention "Diátaxis" or "documentation framework"; or when promoting,
  relocating, or writing a project-neutral version of a document that already
  exists.
metadata:
  tags: documentation, technical-writing, tutorials, guides, reference, diataxis
---

# Documentation

## The four types

| Content serves | User is learning (study) | User is working (application) |
| -------------- | ------------------------ | ----------------------------- |
| **Action**     | Tutorial                 | How-to guide                  |
| **Cognition**  | Explanation              | Reference                     |

- **Tutorial**: learning-oriented lesson; the user follows guided steps to gain skills
- **How-to guide**: task-oriented recipe; the user solves a specific real-world problem
- **Reference**: information-oriented description; the user looks up facts while working
- **Explanation**: understanding-oriented discussion; the user reflects on concepts

## Workflow

1. **Classify**: name the type each piece of the request needs, using the table
   above. Does it inform action or cognition? Does it serve study or work? Done
   when every piece maps to exactly one type. If the answer names more than one
   type, settle the shape under [Mixed requests](#mixed-requests) before drafting.
2. **Read the deep reference**: load the sections of
   [references/diataxis.md](references/diataxis.md) for the types in play, which
   carry each type's principles, language patterns, and list of what that type
   must not contain. Add the compass for content that resists placement, and the
   tutorial-vs-how-to or reference-vs-explanation section when two types compete
   for the same content.
3. **Draft**: write each piece to its type's principles.
4. **Purity check**: walk the draft heading by heading and name the type each
   heading serves. A heading serving two types either splits, or its off-type
   material moves to the heading that owns it. Done when every heading in the
   draft carries exactly one type.
5. **Review**: for each type present, check the draft against that type's
   principles and against the reference's list of what that type must not
   contain. Done when every type present has been checked, every hit fixed, and
   every literal asserted anywhere in the draft traced to the product or its
   official documentation: URLs, paths, version numbers, field names, in code
   samples as much as in reference tables. Reference asserts certainty, so an
   unverified fact is a defect of the type and not merely an error; and a reader
   copies a how-to, so a fabricated literal there costs more than one in a
   lookup table.
6. **Place it**: link the document from where its readers already look, and to
   its siblings. Link inline at first mention where a sibling answers the
   digression, and add a Related footer for discoverability. When no
   documentation set exists yet, the deliverable includes its own entry point:
   nominate or create the document readers will arrive at first, link the set
   from it, and cross-link siblings. Done when a reader who does not know the
   document exists would reach it anyway. An unlinked document is close to no
   document.

Working on a document that already exists, rather than drafting one, has its own
moves: read [references/lifecycle.md](references/lifecycle.md) before promoting a
document to a wider audience, relocating it, or writing a project-neutral version
of it.

## Mixed requests

When nothing fixes the document count, write one document per type and stop
here. When the requester has fixed the count on another axis (per question, per
platform, per audience, per service), each document carries the types its slice
needs, and the rest of this section applies to each of them. It applies whenever
one artifact must carry more than one type: one file, one README, one Confluence
page, one PDF. Reshaping an existing single document is the same case.

One document, one contiguous block per type. A type with several distinct goals
gets several sibling headings inside its block. Headings are reader-facing, never
type names: "Getting started", not "Tutorial"; "Sizes, quotas, and commands", not
"Reference".

Pick the order from the reader's intent:

- Arriving to **do** something: tutorial, how-to, explanation, reference. The
  linear read runs get it working, do real tasks, understand why, and the bulky
  lookup material sits last, where readers arrive by link or contents list.
- Arriving to **understand** something (handover, design doc, stakeholder
  review): explanation, tutorial, how-to, reference.

Whichever the intent, explanation leads when the first action commits the reader
in a way they cannot easily undo: spending money, changing an account tier,
destroying data. Depart from the order for other reasons when the material
demands it, and say why in your response.

No framing preamble ahead of the first block. When a how-to or reference block
leads, one orienting sentence is permitted; a leading explanation already does
that work. Status, provenance and last-verified dates are facts about the
artifact, so they are reference: give them a heading inside the reference block
rather than a preamble.

Omit any type the request does not need. A guided walkthrough whose success you
cannot guarantee, because it depends on approvals, quotas, or third parties, is a
how-to and not a tutorial.

Purity holds per block, on the same terms as a standalone document of that type.
When a block bleeds, the tutorial drifting into why or the how-to growing a full
options table, the bleeding material moves to the block that owns it and the
original links to it by anchor. Where the format does not support anchors, name
the target section in prose instead. Showing the one command a step needs is not
bleed; specifying every command is.
