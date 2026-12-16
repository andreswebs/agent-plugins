---
name: doc-nav
description: Probe a documentation site for agent affordances and write a navigation guide later agents can load as a skill. Use when asked to probe or map how an agent should navigate a platform's official documentation, to re-probe a docs-navigation guide that already exists, or to integrate a reviewed candidate guide into a skill.
metadata:
  argument-hint: "<platform or docs-url> [seed question] [path to prior guide], or a candidate to integrate"
---

# doc-nav

```sh
AGENT_ARTIFACTS_DIR="${AGENT_ARTIFACTS_DIR:-$(pwd)/.local/data/agentartifacts}"
mkdir -p "${AGENT_ARTIFACTS_DIR}/doc-nav" && echo "${AGENT_ARTIFACTS_DIR}/doc-nav"
```

Run this once when the run opens, and use the printed directory for every
path below. A guide is a loadable skill whose directory name must match its
`name:`, so guides carry no stamp; a re-probe's history is its candidate.

Discover how an agent can most cheaply read a platform's docs, and record it so
no later agent repeats the discovery. Run once per platform. The output is one
file: a navigation guide, already shaped as a skill.

Inputs: a platform name or a docs URL, required. A **seed question**, optional,
which deepens the page map. A prior guide, optional, which selects re-probe mode.

The most useful seed question names the one operation most likely to be
closed: behind a key, an account, a paid tier or a challenge page. The
surprises a probe finds sit at the boundary between what the docs
describe and what an agent can reach (metered credits on an open API, a
challenge page in front of a public catalogue, a REST service the docs
list that answers no one).

A probe often runs on behalf of a project, under a **brief**: the project's
name, its purpose, the organisations and identifiers it cares about, a
contact mailbox, an agent string. The brief may steer what you probe and
which seed question you ask, but it stays out of the guide, because the
guide is loaded by every later agent on every project that touches the
platform. In the guide:

- position the platform among its peers, never relative to the project
  that asked ("the primary source for the project" is a leak);
- write provenance as verification, the date and what was checked, not as
  the history of who probed it and why;
- put seed values (an organisation, a DOI, an id the brief supplied) in
  placeholders such as `${DOI}`, not as literals;
- send no mailbox or agent string in any recipe, and leave a header the
  platform does not require out of the recipe altogether.

Before step 1, write the brief's own terms, one per line, to a file outside
the guide's directory: the project's name and short names, every seed
organisation and identifier, the mailbox, any agent string. Step 7 checks
the guide against it.

A seed question may arrive at any point before step 7. Accept it in flight and
carry on from wherever the run is: the probe output is unaffected and only steps
4, 6 and 7 consume it. Do not defer it to a later run. The guide this run writes
lands at the path step 7 names, which makes that later run a re-probe: read-only,
unable to amend the guide, and needing a human to integrate what it finds. The
tidier-looking option is the one that costs a human.

## Modes

**Probe** when no prior guide exists. **Re-probe** when one does. **Integrate**
when the request is to integrate a candidate a human has already reviewed; it
skips the probing and is described in
[references/integrate.md](references/integrate.md).

Say which you are in before starting. A prior guide counts whether or not it was
handed to you: before declaring a probe, look for `<platform>-docs-nav/` under
`${AGENT_ARTIFACTS_DIR}/doc-nav/`, where a probe writes, then under each
directory on `SKILLPATH`, where reviewed guides are loaded from.

The prior guide is read-only, whatever the request sounds like. "Update the docs
guide" means emit a candidate under `${AGENT_ARTIFACTS_DIR}/doc-nav/candidates/`
for the human to integrate: its gotchas were learned across whole research sessions and
no probe can rediscover them. In re-probe mode read the prior guide now, run
steps 1 to 7, then reconcile as
[references/re-probe.md](references/re-probe.md) describes.

## 1. Enumerate the properties

"The docs" is usually several properties with different affordances. Resolve
each of these six kinds with web search scoped to the vendor:

developer/API docs, help center, API spec host, source repo, community or
tutorials, changelog or status.

A kind may resolve to several hosts, and on a layered project that is the normal
case rather than an oddity: a framework's docs, the product's docs built on it,
and a CLI documented only in its README are three developer-docs properties.
Give each its own row. Affordances, search paths and fast paths are per host, so
merging them loses the thing the table exists to record.

Each resolves to one of three states: a host; "looked for, none found"; or
found, but a different shape than the kind implies. The third is the one that
gets lost. A community that is a bug tracker, a changelog that is one page per
product: record what it actually is, since a later agent routing by kind will
otherwise look for something that was never there.

The six are a floor. Add a row for anything else that documents the product: a
generated data or model catalog, a per-language SDK repo, a provider registry, a
package index, a third-party docs index. A capability documented only off-vendor
is invisible to every later step, so it is caught here or not at all.

Two searches normally answer all six: one for the vendor's docs, which also
resolves the docs URL when only a name was given, and one `site:github.com` for
the source repo. The docs site's own top nav and footer are the third source and
carry the properties a search will not surface. Spend the searches even when the
answer feels obvious; the recorded absences weigh as much as the hosts.

**A search result is a lead, not evidence.** A lead becomes a finding by one
fetch: confirm every host, path, redirect target and affordance before recording
it. Whatever a probe merely points at is a lead too.

A platform name can resolve to more than one project, and a renamed org keeps
answering at its old path through a 301. A dead namesake with a near-identical
description will outrank the live project in some searches. The repo host's API
settles it in one call per candidate, and `full_name` reveals a rename:

```sh
for REPO in "${ORG_A}/${NAME}" "${ORG_B}/${NAME}"; do
    curl -s "https://api.github.com/repos/${REPO}" |
        jq -r '"\(.full_name) archived=\(.archived) pushed=\(.pushed_at) stars=\(.stargazers_count)"'
done
```

Read the star count alongside the rest: it is what makes a dead namesake outrank
the live project, so a high-star archived repo is the case this check exists for,
not a reason to doubt the result.

Record the authoritative one and name the impostor in Gotchas.

Done when each of the six kinds has a row in one of the three states, so does
every off-vendor surface found, and the platform name resolves to exactly one
recorded project.

## 2. Probe each web property

```sh
scripts/probe.bash "${DOCS_URL}" "${LEAF_PAGE_PATH}"
scripts/probe.bash --skip-root "${SAME_HOST_OTHER_PREFIX}" "${LEAF_PAGE_PATH}"
```

Only web properties are probed; a source repo and a community channel are
recorded from step 1 as they are. Properties often share one host under
different prefixes, so pass `--skip-root` for the second and later properties
on a host whose root has already been probed.

Pass a leaf page path. A stale path answers through a 301 and the raw-markdown
section then profiles the redirect target; on a soft-404 host the path may never
have existed at all, and answers 200 with the shell. The probe banners both, the
second once the miss baseline makes it decidable, and skips the raw-markdown
section rather than filling it with rows about a shell. Re-run with a real page
in both cases.

Do not resolve the leaf with `curl -I` alone: a soft-404 host returns 200 for
every path, so the status code proves nothing and the only thing that separates a
page from a miss is its byte size against the baseline. Take the candidate from
an index or the site's own sidebar rather than from a search result. Without a
page path that section reports itself unprobed and stays unprobed in the guide.
The docs root's own raw
variants are probed beside the leaf's, because a section root's raw form is
often `<base>/index.md` where the leaf form is `<page>.md`.

Run one probe per tool call: each issues roughly 40 sequential requests at up
to 20 seconds each.

Small national or institutional services throttle sooner than vendor
platforms: two dropped or throttled the probing address partway through.
Against such a host, space requests sent by hand one every few seconds
from the first, leave minutes between probes of its properties, and read
a report whose later rows turn to timeouts, 429s or connection failures
after normal early answers as throttling, not as absent affordances:
wait and probe again later before recording them.

Every complete report ends with `== probe complete: <base>`. Check for the line
before reading a report: every section a partial report did reach reads
normally, and a wrapper's exit status reports its own success, not the
script's. A report that simply stops was killed or is still being written, so
re-run it. A report ending in a shell error reproduces on re-run, so record that
property by hand and log the crash as a gotcha.

Done when every web property has a report ending in its completion line.

## 3. Read the probe, then read what it points at

The report opens with a **miss baseline**: what this host answers for a path
that cannot exist. Read it first, because it decides how every 200 below it is
read; the report flags catch-alls and tallies real hits only.

- Index files hit under both the host root and the docs base at different sizes
  are two files; record both paths.
- A raw variant an order of magnitude under the rendered row is source, not
  output. On MDX frameworks (Starlight, Docusaurus, Mintlify) expect import
  statements, `:::tip` directives, component tags, and repo-relative asset paths
  that do not resolve on the web. Check whether any content is generated by a
  component and therefore missing from the raw form, and record the dialect in
  the guide's fast-path row.
- The framework fingerprint sets an expectation; the probe settles it. When they
  disagree the probe wins and the disagreement is a gotcha. Weak hints are bare
  tokens and are not findings on their own.

Then follow what the probe named, because the fixed candidate list cannot reach
any of these:

- **Every index that hit is read for links to other machine-readable
  resources**, not only for page links; an index routinely advertises spec paths
  nothing could have guessed. The report prints the `Sitemap:` lines of
  `robots.txt` for the same reason: a second sitemap outside the docs prefix is
  a whole property.
- **An index entry can be another index.** Descend before concluding anything
  about coverage: a top-level index that reads as complete may hold most of the
  docs behind a handful of sub-index links.
- **A framework match can name a host you have not probed.** A help-center
  fingerprint usually points at a vendor instance on another domain with its own
  affordances. Probe that host too, then correct the property row from step 1.
- **When no markdown affordance exists, the source repo is the fallback**: raw
  files at `raw.githubusercontent.com/<org>/<repo>/<branch>/<path>`, or a
  shallow clone for local grepping. It is also the only route when a docs page
  defers its content elsewhere, so read the repo before recording any topic as
  undocumented.
- **A challenge page in front of the docs ends probing of that host.**
  When the miss baseline or the leaf answers with a bot challenge (a
  verification page or a script check, often under a 403 or 503) rather
  than content, stop sending requests to that host and read the same
  material, in this order, from the API host's own spec (an OpenAPI or
  Swagger file served beside the API), the source repo, and an archived
  copy in the Wayback Machine (`https://web.archive.org/web/<YYYYMMDD>/<page URL>`).
  Record the challenge as a gotcha and date each fallback read, since an
  archived page can be older than the live one.
- **List the docs tree with byte sizes before reading any of it.** The miss
  baseline settles what a 200 means for a path that does not exist; nothing
  settles it for a page that exists and is empty. A stub renders as a full-sized
  page, complete with navigation and chrome, and reads as documentation:

  ```sh
  curl -s "https://api.github.com/repos/${ORG}/${REPO}/git/trees/${BRANCH}?recursive=1" |
      jq -r --arg d "${DOCS_PREFIX}" '.tree[]
          | select(.type == "blob" and (.path | startswith($d)))
          | "\(.size)\t\(.path)"' | sort -n
  ```

  The `type == "blob"` filter matters: directory entries carry no size and sort to
  the top as `null`, right where the stubs you are looking for belong.

  A page far smaller than its siblings, typically a few dozen bytes, is a stub
  whose real content lives in another property. Record where each one actually
  points, because concluding a topic is undocumented from a stub is the same
  error as concluding it from a soft-404, and neither the status code nor the
  rendered size shows it. One call covers the whole property.

Done when every 200 is classified, every host and resource the probe named has
been followed, and every index has been opened, recursively.

## 4. Find the search path

A property with no `.md` and no index is reachable only by search, so every
property needs one recorded. In priority order:

1. A documented search API. A docs MCP server first, which the probe requests at
   `/mcp`, `/server.json` and `/.well-known/mcp`: a GET returns a JSON tool
   descriptor, a JSON-RPC POST calls the tools, and those usually cover
   retrieval as well as search, so one call can answer a question outright.
   Failing that, ReadMe, GitBook and Mintlify each expose a search API.
2. A client-side search index. The report's `search engine hints` section counts
   provider tokens in the page, and its index table probes Pagefind's entry file
   under both prefixes. Algolia's `appId`, `apiKey` and `indexName` sit in the
   page HTML or its JS bundle and can be queried directly; static engines
   (Pagefind, Orama, Lunr) ship the whole index as files, pulled and queried
   without a key. A framework match implies its default search engine even when
   the token count is empty, so look that default up before falling through.
3. A vendor help-desk API. A Zendesk or Intercom instance has its own article
   API, usually unauthenticated for public content.
4. Site-scoped web search. Always works, needs no keys, and is the honest answer
   for most help centers.

Take the highest tier that actually works.

Done when every property has a search path recorded in its exact form, not as a
tier number.

## 5. Check fidelity with your own fetch tool

Status codes prove what the server sends. They say nothing about what survives
the tool you read with, and that is where the expensive failures live: a page
whose code blocks are silently dropped reads as a page with no examples.

**The raw source variant is the reference.** Extract its headings and its first
fenced block deterministically:

````sh
curl -s "${RAW_URL}" | awk '/^```/{f=!f} !f && /^#{1,6} /{sub(/^/, FNR ": "); print}'
curl -s "${RAW_URL}" | awk '/^```/{n++} n==1 || (n==2 && /^```/){print} n==2 && /^```/{exit}'
````

The heading extractor tracks fences rather than grepping for `^#`, because a
documentation page about Markdown has Markdown inside its examples and a bare
grep counts those as headings. That over-count lands hardest on exactly the pages
this check matters most for.

Then fetch the page by the fast path and again rendered with your default fetch
tool, asking each time for every heading verbatim and in order and the first
fenced code block reproduced exactly, and diff both against the reference.
Enumerate rather than count: both reads can match the source's heading count
while one injects a title and the other drops a fence's language tag.

Divergence comes in two tiers. Lost or added content disqualifies a read from
the fast path: a dropped code-fence language tag, a dropped block or table, a
heading absent from the source or injected into the read. Whitespace inside a
fenced block is content, not formatting: a read that strips blank lines can
invert the example it reproduces, turning a `---` slide break into a setext
heading underline, and the page's own subject is then the thing it teaches
wrongly. Structural
normalisation that keeps every heading's text and order, such as a shifted
heading level, is recorded as a gotcha on that read. More is not better: a
rendered page can carry more tables than its source because MDX components
expand into HTML, and that is a different document at many times the byte cost.

Route the fast path to the cheapest read that was not disqualified; when reads
are equally faithful, cost decides. Record the byte ratio from the probe's
raw-markdown section. When the only read of a property is disqualified, record
that as a gotcha on the property, so the guide says it is unfaithful and it is
all you have.

Carry rows for other fetch tools forward from the prior guide rather than
re-testing them. Record alongside them whatever else governs reading this
property with your tools:

- the extraction prompts that hold fidelity: verbatim output, one precise thing
  per call, and when mining an index every link whose title or path matches a
  keyword rather than a summary of the file
- response caching, which serves a stale page within its window
- any file too large to fetch whole, `llms-full.txt` being the usual one
- the byte size of the largest page you fetched. Per-page size is the one that
  surprises: a reference page can pass 100 KB and exceed a single read while
  every index warning in the guide reads as already covering it. When a
  property's pages run that large, record the section-level habit, listing
  headings and reading one section, as that property's fast path

Done when Tooling notes holds a row per tool, naming what survived.

## 6. Build the page map

Landmarks first: 8 to 15 rows from `llms.txt` or `sitemap.xml` describing the
shape of the docs. The budget covers landmarks alone; seeded rows are added
below them and do not count against it.

Each "Yields" cell comes from the index's own description or from fetching that
page. A cell inferred from a URL slug is worse than a missing row, because it
will be believed.

A flat index has no sections to lift landmarks from. Group its links by path
prefix to find the areas, then pick one real page per area as that area's row,
so every cell still has a description behind it. Give the area's page count in
the cell, since that is what conveys shape.

A recursive index wants the opposite move: the landmark row is the sub-index
itself, carrying its page count, because that count is the shape.

A property with fewer pages than the budget wants neither. List every page with
its byte size: the budget is a ceiling on rows, not a target, and grouping
siblings to stay under it throws away the per-page sizes that are the most useful
thing a small property can tell a reader.

Given a seed question, fetch the pages that answer it and add deep rows for the
corner it lands in, under their own subheading in the table so the landmarks
still read as a map.

A seed question often spans properties, so add rows under each one it touches. A
question about an org-wide capability typically needs two: the CLI or API side
and the admin-console side are documented separately. When a seed does span
properties, that is a finding in its own right and belongs in the routing notes
and the Properties table's "answers which questions" column, because it
generalises to questions the page map never anticipated.

Done when Coverage names which it is: landmarks only, or landmarks plus the
seeded corner, naming every property the seed reached. A seed that arrived after
the landmarks were chosen is named as such, because those rows were picked
without it in view and are a weaker map than a seeded run would have produced.

## 7. Write the guide

Read `assets/template.md`, then write the filled guide in one step to
`${AGENT_ARTIFACTS_DIR}/doc-nav/<platform>-docs-nav/SKILL.md`, or to
`${AGENT_ARTIFACTS_DIR}/doc-nav/candidates/<platform>-docs-nav/SKILL.md` in
re-probe mode, creating the guide's directory if absent. Writing from the template you have just read keeps every section in
front of you; a copied intermediate is a file the harness has not seen, and
skipping the template is what drops a section. Leave no template placeholder standing;
an empty section is a claim. A shell variable in a recipe, such as a seed
value held back from the brief, is the reader's input, not a placeholder.

Set `name:` to `<platform>-docs-nav`, matching its directory. Write the
`description` for match-on-research, naming the platform and the topics its
properties actually cover, so the guide fires when someone researches that
platform: the produced guide carries the broad trigger, not this skill.

Write prices as `10 USD` rather than a dollar sign followed by digits anywhere
in the guide: the skill loader substitutes that form from invocation arguments
before the agent reads the body, and the file on disk gives no sign of it.

Escape a pipe inside a table cell as `\|`, backticks included: a fenced span does
not protect it, and the cell after it is silently dropped rather than raising an
error. The guide is almost entirely tables, and the paths, flags and option
strings it records are where pipes turn up.

Reader-length documents that answer the seed question go in `references/`
beside the guide, linked from its `## Companion documents` section. The guide's
root holds `SKILL.md` and directories, nothing else.

Keep the guide itself short enough to be worth loading. Its description fires it
into context whole, on every question about the platform, so its cost is paid
before it has helped anyone. Affordances, gotchas and routing earn their space;
prose restating what the page map already shows does not. When the guide starts
to approach the size of the docs it maps, that is the signal to cut it, not to
add a section, and it is the reason reader-length material belongs in
`references/`, which loads only when linked.

When the probe ran under a brief, check the written guide against the terms
file before reporting it:

```sh
scripts/brief-check.bash "${GUIDE_DIR}" "${BRIEF_TERMS}"
```

It prints every hit as `<file>:<line>:<term>` and exits 1 when anything
hit. Rewrite each hit by the rules under Inputs and run it again; the guide
is not finished until it exits 0. A term that must stay because it is the
platform's own name or a public identifier of the platform itself was not a
brief term: remove it from the terms file, not from the guide.

Report the path, and the search-path entry that loads the guide, which is the
parent directory rather than the guide's own:

```sh
SKILLPATH="${AGENT_ARTIFACTS_DIR}/doc-nav"
```

Done when every section is filled, no template placeholder is left standing, the written
file has been verified, the brief check exits 0 when a brief applied, and the
path and its load line are reported.

Verify with a check that needs no tooling, because a broken table drops a cell's
data rather than raising an error and nothing else will catch it:

```sh
awk '/^\|/ { gsub(/\\\|/, ""); n = gsub(/\|/, "|")
             if (h == 0) h = n
             else if (n != h) printf "%s:%d: %d pipes, header has %d\n", FILENAME, FNR, n, h
             next }
     { h = 0 }' "${GUIDE}"
```

The `h = 0` on every non-table line is what makes it usable: a guide holds
several tables of different widths, and one counter across the whole file
reports every table after the first as broken. Both `gsub` calls act on the
whole line implicitly: a field reference written as a dollar sign and a digit
is rewritten by the skill loader before the agent reads this file, so none
appears here.

Run a Markdown linter as well when one is available; it catches the rest.
