---
name: arxiv
description: "Turn an arXiv paper into complete local Markdown: full text, LaTeX equations, tables, references and figures copied by a script from arXiv's HTML and counted against it. Use when the user wants an arXiv paper, given as an id, a link or a title, converted, saved or read as Markdown with its figures, when another step needs a paper's equations and tables intact rather than extracted from a PDF, or when a paper converted earlier needs checking, repairing or a newer version."
metadata:
  argument-hint: "one or more arXiv ids, links or titles, optionally a version (v4) and a directory to save under"
---

# arXiv to Markdown

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/arxiv" && echo "${AGENT_ARTIFACTS_DIR}/arxiv"
```

Run this once when the run opens, and use the printed directory as the default
place to save papers.

The **script copies and counts; you repair**. The text of a paper is never
retyped: `scripts/arxiv_md.py` converts arXiv's HTML, then looks for every
section, equation, table, figure, reference and run of prose of that HTML in the
Markdown. You touch only the places it reports as missing.

It needs `uv` and network access, and no key. `SKILL_DIR` below is this file's
directory. arXiv's pace, which the script keeps, and its reuse terms are in
[references/arxiv-terms.md](references/arxiv-terms.md).

## What a paper becomes

```text
<directory>/<slug>/
  <author>.<year>.<slug>.md    the paper
  img/                         its figures, absent when it has none
  source.html                  the HTML it was converted from
  arxiv.json                   id, version, license, counts and gaps
```

`<author>` is `lastname`, `lastname1-lastname2`, or `lastname1-et-al` for three
or more; `<year>` is that of the first version. The folder carries no timestamp,
because an arXiv version never changes and so names its content:

- The same version already there: the script reports `present` and fetches
  nothing more.
- Another version, or a folder of that name it did not make: it writes to
  `<slug>-<version>` and leaves the first alone.

## Steps

### 1. Identify the paper

An id or a link is used as given; without a version it means the latest. For a
title, ask arXiv:

```sh
curl --silent --show-error --max-time 120 --get "https://export.arxiv.org/api/query" \
    --data-urlencode "search_query=ti:\"${TITLE}\"" --data-urlencode "max_results=5"
```

Accept a hit only when its title is the same work and any author the user named
is among its authors. Otherwise show the candidates and ask.

**Done when** every input has an arXiv id, or is reported as not found.

### 2. Convert

Once per paper, one after another, since the pace is shared:

```sh
uv run "${SKILL_DIR}/scripts/arxiv_md.py" "${ARXIV_ID}" --out "${DIRECTORY}"
```

`DIRECTORY` is the one the user named, or the default. Figures come at one every
three seconds, so allow a long timeout. Read the exit status:

| Exit | Meaning                                           | Next                         |
| ---- | ------------------------------------------------- | ---------------------------- |
| `0`  | Complete, or `present`                            | Step 4                       |
| `3`  | Converted, with gaps                              | Step 3                       |
| `4`  | arXiv has no usable HTML; nothing was written     | Step 4, offering the PDF link |
| `1`  | Network failure, refusal, or no such paper        | Report the message           |

On exit `4` the paper has no Markdown: a version built from its PDF would lose
the equations and tables that make this copy worth having.

**Done when** every paper has an exit status that has been read.

### 3. Repair the gaps

`check_gaps` are places the Markdown differs from the HTML. For each, find the
element in `source.html` by the id in `where`, and copy what is missing into the
Markdown from there. For a `count` gap, find which element makes the difference
first: the counts can also disagree because the paper uses an unusual layout,
and then the text needs no change. For an `image` gap, fetch the file again at
arXiv's pace.

`arxiv_gaps` are places arXiv itself could not convert, so the HTML has nothing
to copy. Leave them as they are and report them.

After editing, check again, which reads only local files:

```sh
uv run "${SKILL_DIR}/scripts/arxiv_md.py" --check "${PAPER_DIR}"
```

`--rebuild` converts again from arXiv and overwrites repairs made by hand.

**Done when** `check_gaps` is empty, or each one left has been explained by
looking at its element.

### 4. Report

For each paper: the path of the Markdown, its title and version, and its
license, with whether it may be shared (`reuse` is `license`) or is for reading
only (`link-only`). Put anything incomplete first: `arxiv_gaps`, unexplained
`check_gaps`, and papers without HTML with their abstract and PDF links.

**Done when** every input is accounted for.

## Reading the Markdown

- Markdown has no merged cells. A merged value is repeated in each cell it
  covers, and a row that is one merged cell is a heading with blanks after it.
- Algorithms are lines of text with formulas, and code listings are fenced.
- Citations keep the paper's own labels, which the reference list repeats.
