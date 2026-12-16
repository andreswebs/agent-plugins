# Workflow Patterns

## Complete End-to-End Workflow

Connect to the browser, automate navigation, then clean up:

```sh
# 1. Get browser-level WebSocket URL
BROWSER_WS=$(curl -s -H "Host: localhost" http://headless-browser:9222/json/version \
  | jq -r '.webSocketDebuggerUrl' \
  | sed 's|//localhost|//headless-browser:9222|')

# 2. Connect and automate
agent-browser connect "${BROWSER_WS}" && \
agent-browser open https://example.com && \
agent-browser wait 2000 && \
agent-browser snapshot -i
```

---

## One-time Automation (connect, run in one block)

```sh
BROWSER_WS=$(curl -s -H "Host: localhost" http://headless-browser:9222/json/version \
  | jq -r '.webSocketDebuggerUrl' \
  | sed 's|//localhost|//headless-browser:9222|')

agent-browser connect "${BROWSER_WS}" && \
  agent-browser open https://example.com && \
  agent-browser wait --load networkidle && \
  agent-browser screenshot page.png
```

---

## Persistent Session (reuse connection across multiple commands)

Get the connection once and reuse it for multiple navigation steps:

```sh
# Get connection info once
CONNECT_CMD=$(./scripts/get-connection.sh | jq -r '.connect_command')

# Reuse across multiple commands
$CONNECT_CMD && agent-browser open https://site1.com && agent-browser snapshot
$CONNECT_CMD && agent-browser open https://site2.com && agent-browser screenshot
```

---

## Navigate and Screenshot

```sh
agent-browser connect "${BROWSER_WS}" && \
  agent-browser open https://example.com && \
  agent-browser wait --load networkidle && \
  agent-browser screenshot --full result.png
```

---

## Get Current URL and Snapshot

```sh
agent-browser connect "${BROWSER_WS}" && \
  agent-browser get url && \
  agent-browser snapshot -i
```
