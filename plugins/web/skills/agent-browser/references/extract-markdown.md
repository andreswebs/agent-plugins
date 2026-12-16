# Extracting page content as Markdown

Use `agent-browser get html` piped through `html2markdown` to convert a loaded
page (or a scoped element) into clean Markdown. This preserves headings, code
blocks, lists, and blockquotes automatically.

`agent-browser get text` is the wrong tool for this — it returns plain text
with all structure stripped, requiring manual reconstruction of formatting.

## Prerequisites

`html2markdown` (v2.x) must be on `PATH`:

```sh
brew install html-to-markdown   # macOS
# or
go install github.com/JohannesKaufmann/html-to-markdown/v2/cmd/html2markdown@latest
```

## Session

Capture runs in a named session, so it never touches the shared default browser.
Pass `--session` on every invocation, or re-export the id inline in each command
when your shell does not persist between them:

```sh
export AGENT_BROWSER_SESSION="$(agent-browser session id --scope worktree --prefix capture)"
```

End with `agent-browser close`, which closes this session alone. `close --all`
closes every session on the machine, including other agents' and the human's.

## Naming the output

Default the basename to the URL's final path segment, so a batch of captures
stays consistent across sessions and agents:

```sh
export URL="https://example.com/p/how-memory-works"
export OUT="${HOME}/md/how-memory-works.md"   # from the trailing slug
```

## Basic usage

Scope to the article element, which skips most nav and footer chrome. The two
plugin flags are off by default; without them, tables and strikethrough are
silently dropped:

```sh
agent-browser get html "article" \
  | html2markdown --domain="${URL}" --plugin-table --plugin-strikethrough \
  > "${OUT}"
```

Fall back to `main` where there is no `<article>` element.

## Provenance

Prepend frontmatter at capture time, while the URL is still in hand. Nothing
downstream can recover it later:

```sh
cat > "${OUT}.tmp" <<EOF
---
source: ${URL}
title: $(agent-browser get title)
retrieved: $(date -I)
---

EOF
cat "${OUT}" >> "${OUT}.tmp" && mv "${OUT}.tmp" "${OUT}"
```

Add `author` and `published` from the page's byline when the article carries one.

## Verify the capture

A paywalled or JS-empty page still yields a plausibly sized file made almost
entirely of subscribe chrome. Check before the file enters an archive:

```sh
grep -c '^#' "${OUT}"                                    # heading count
wc -c "${OUT}"                                           # body size
grep -in 'paywall\|upgrade to paid\|this post is for' "${OUT}"
```

The capture succeeded when the heading list matches the article's visible
sections and the paywall grep returns nothing. One or two headings, or a hit on
the paywall grep, means the body never loaded: retry through the headed-browser
path below.

## Full workflow for a bot-protected site (e.g. Medium)

All flags must be set inline in the same shell invocation as `agent-browser open`
(see [bot-protected-sites.md](bot-protected-sites.md)):

```sh
AGENT_BROWSER_EXECUTABLE_PATH="/Applications/Chromium.app/Contents/MacOS/Chromium" \
AGENT_BROWSER_ARGS="--disable-blink-features=AutomationControlled" \
agent-browser --session "${AGENT_BROWSER_SESSION}" \
  --headed \
  --profile "${HOME}/Library/Application Support/Chromium/Default" \
  open "${URL}"

agent-browser --session "${AGENT_BROWSER_SESSION}" wait --load networkidle
agent-browser --session "${AGENT_BROWSER_SESSION}" get html "article" \
  | html2markdown --domain="${URL}" --plugin-table --plugin-strikethrough > "${OUT}"
agent-browser --session "${AGENT_BROWSER_SESSION}" close
```

## Selector guidance

| Site type           | Selector to try                    |
| ------------------- | ---------------------------------- |
| Medium articles     | `article`                          |
| Generic blog/news   | `article`, then `main`             |
| Documentation sites | `main`, `#content`, `.content`     |
| Fallback            | omit selector — gets full `<body>` |

## html2markdown options

```sh
# Drop nav/ads/footers when no single element scopes the article
agent-browser get html "body" | html2markdown \
  --include-selector="article" \
  --exclude-selector="nav,.ad,footer" > "${OUT}"
```

`--domain` resolves relative hrefs against the source site, so links still work
in the saved file. Run `html2markdown --help` for the full option list.
