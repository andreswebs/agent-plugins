# Troubleshooting

## "Connection refused" on port 80

**Cause**: Using `http://headless-browser` without a port number — defaults to port 80.

**Fix**: Always specify port 9222:

```sh
http://headless-browser:9222
```

---

## "Host header is specified and is not an IP address or localhost"

**Cause**: Chrome's CDP security check rejects requests missing a valid Host header.

**Fix**: Add `-H "Host: localhost"` to every `curl` CDP request:

```sh
curl -s -H "Host: localhost" http://headless-browser:9222/json/version
```

---

## "No page found" / browser has no open tabs

**Cause**: Connecting to a page-level endpoint (`/devtools/page/...`) instead of a browser-level endpoint. `agent-browser connect` requires a browser-level WebSocket URL.

**Fix**: Connect to the browser-level endpoint from `/json/version`:

```sh
BROWSER_WS=$(curl -s -H "Host: localhost" http://headless-browser:9222/json/version \
  | jq -r '.webSocketDebuggerUrl' \
  | sed 's|//localhost|//headless-browser:9222|')
agent-browser connect "${BROWSER_WS}"
```

---

## "Failed to connect via CDP"

**Cause**: Incorrect WebSocket URL — wrong protocol, wrong hostname, or missing path.

**Fix checklist**:

- Use `ws://` protocol, not `http://`
- Use the container name (`headless-browser`), not `localhost`
- Include the full path: `/devtools/browser/<BROWSER_ID>` (required for `agent-browser connect`)

Correct:

```
ws://headless-browser:9222/devtools/browser/<BROWSER_ID>
```

Incorrect:

```
http://localhost:9222/devtools/browser/<BROWSER_ID>
ws://headless-browser:9222/devtools/page/<PAGE_ID>
```

---

## Debugging

Enable verbose output from agent-browser:

```sh
agent-browser --debug connect ws://headless-browser:9222/devtools/browser/<BROWSER_ID>
```

Inspect browser container logs:

```sh
docker logs headless-browser
```

Test the raw CDP WebSocket connection directly:

```sh
# Requires wscat: npm install -g wscat
wscat -c ws://headless-browser:9222/devtools/browser/<BROWSER_ID>
```
