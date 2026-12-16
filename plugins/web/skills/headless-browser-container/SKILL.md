---
name: headless-browser-container
description: Connect to headless Chrome/Chromium running in a Docker container using agent-browser CLI and Chrome DevTools Protocol (CDP). Use when automating a browser in Docker, connecting to remote Chrome or Chromium, working with CDP WebSocket connections, running headless browser automation in isolated containers, or using agent-browser CLI against a Docker network service.
compatibility: Requires agent-browser CLI v0.17.0+, Docker shared network, headless Chrome/Chromium exposing CDP on port 9222
---

# Headless Browser in Docker Container

## Prerequisites

- Browser container running with CDP exposed (port 9222), container name: `headless-browser`
- `agent-browser` CLI v0.17.0+ installed in agent container
- Containers share a Docker network
- No local browser install needed — skip `agent-browser install`

## Quick Start

**Recommended — use the helper script:**

```sh
./scripts/get-connection.sh
```

- Outputs JSON with a ready-to-use connect_command.

Extract and run the `connect_command` from the JSON output, then automate:

```sh
agent-browser connect ws://headless-browser:9222/devtools/browser/<BROWSER_ID>
agent-browser open https://example.com
agent-browser wait --load networkidle
agent-browser snapshot -i
```

**Manual — get browser WebSocket URL and connect:**

```sh
BROWSER_WS=$(curl -s -H "Host: localhost" http://headless-browser:9222/json/version \
  | jq -r '.webSocketDebuggerUrl' \
  | sed 's|//localhost|//headless-browser:9222|')
agent-browser connect "${BROWSER_WS}"
```

## Environment Variables

- `BROWSER_HOST`: Container hostname (default: `headless-browser`)
- `BROWSER_PORT`: CDP port (default: `9222`)

## Critical Rules

- **Always include** `-H "Host: localhost"` on every `curl` CDP request (Chrome security requirement)
- **Always use** container name (`headless-browser`), not `localhost`, in WebSocket URLs
- **Use** `ws://` protocol for WebSocket, `http://` only for CDP HTTP endpoints
- **Include full path** in WebSocket URL: `/devtools/browser/<BROWSER_ID>` (required for `agent-browser connect`) or `/devtools/page/<PAGE_ID>` (for direct CDP WebSocket clients)

## Page Operations

```sh
# Verify browser is reachable
curl -s -H "Host: localhost" http://headless-browser:9222/json/version

# List open pages
curl -s -H "Host: localhost" http://headless-browser:9222/json

# Create a page
curl -s -X PUT -H "Host: localhost" "http://headless-browser:9222/json/new?https://example.com"

# Close a page
curl -X DELETE -H "Host: localhost" "http://headless-browser:9222/json/close/<PAGE_ID>"
```

## WebSocket URL Reference

| Target                           | URL format                                                 |
| -------------------------------- | ---------------------------------------------------------- |
| Browser (use with agent-browser) | `ws://headless-browser:9222/devtools/browser/<BROWSER_ID>` |
| Page (direct CDP clients only)   | `ws://headless-browser:9222/devtools/page/<PAGE_ID>`       |

> **Important:** `agent-browser connect` requires a browser-level endpoint. Page-level endpoints will fail with "No page found".

## Tips

- Pages persist across `agent-browser` invocations until explicitly closed — reuse page IDs within a session
- Multiple pages can be open simultaneously; connect by specific page ID
- `agent-browser` runs a daemon to maintain state between commands

## Available Resources

- [scripts/get-connection.sh](scripts/get-connection.sh) — Return browser connection JSON with ready-to-use connect command
- [references/cdp-api.md](references/cdp-api.md) — Chrome DevTools Protocol API reference
- [references/troubleshooting.md](references/troubleshooting.md) — Common errors and fixes (connection refused, Host header, CDP failures)
- [references/patterns.md](references/patterns.md) — Complete workflow examples: one-time automation, persistent sessions, debugging
