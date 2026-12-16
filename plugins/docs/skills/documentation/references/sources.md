# Sources

## Why this file exists, and why nothing links to it

This file records where the material in this skill came from, so the credit is
kept somewhere durable rather than lost.

Nothing links to it deliberately. A context pointer is an instruction to load a
file, and every pointer an agent can follow costs context on the runs that follow
it. Attribution is owed to the people who did the work; it is not something an
agent needs while writing a document. Leaving this file unlinked keeps the debt
recorded and the working path clear.

It follows that this file is for humans reading the skill, and that it should be
updated whenever material arrives from somewhere new.

## Diátaxis

`references/diataxis.md` is a condensation of the Diátaxis framework.

- Author: Daniele Procida
- Source: <https://diataxis.fr/>

The framework's four types, the two axes they sit on, the compass, and the
type-by-type principles and language patterns are all Procida's. The condensation,
the ordering choices, and any local additions are this skill's.

## Local additions

`references/lifecycle.md` and the workflow's placement step come from a field
test of this skill run on 2026-08-25, against a real task: promoting an
operational runbook into a tracked documentation tree, authoring a
project-neutral variant of it, and re-homing an audit document as a companion to
a specification.

The findings that produced them, in the order they were logged:

- The workflow assumed greenfield authoring; three of the four tasks in the test
  were lifecycle operations on documents that already existed.
- Genericising a document changes almost every sentence while changing no types,
  which the framework can predict but did not say.
- Widening a document's audience silently converts its defaults into advice, and
  no type-driven check catches it.
- Nothing prompted registering a new document where its readers would find it.
- The rule that reference facts be traced to the product fits machinery better
  than it fits measurements, which decay instead.
- Document status and provenance had no home, given the ban on preamble.

The purity check was the part of the skill that held up best under test, catching
two real defects in a document that had been through several earlier passes.
