# Chrome DevTools Protocol (CDP) HTTP API Reference

Quick reference for CDP HTTP endpoints when working with headless browser in Docker.

## Base URL Format

```
http://<container-name>:<port>
```

Example: `http://headless-browser:9222`

## Required Header

All HTTP requests must include:

```
Host: localhost
```

This bypasses the browser's host security check.

## Endpoints

### Get Browser Version

```bash
GET /json/version
```

Returns browser metadata including WebSocket debugger URL.

**Example:**

```bash
curl -s -H "Host: localhost" http://headless-browser:9222/json/version
```

**Response:**

```json
{
  "Browser": "Chrome/146.0.7680.31",
  "Protocol-Version": "1.3",
  "User-Agent": "Mozilla/5.0...",
  "webSocketDebuggerUrl": "ws://localhost/devtools/browser/<BROWSER_ID>"
}
```

### List All Pages/Targets

```bash
GET /json
GET /json/list
```

Returns array of all open pages and their connection details.

**Example:**

```bash
curl -s -H "Host: localhost" http://headless-browser:9222/json
```

**Response:**

```json
[
  {
    "id": "PAGE_ID",
    "type": "page",
    "title": "Example Domain",
    "url": "https://example.com/",
    "webSocketDebuggerUrl": "ws://localhost/devtools/page/PAGE_ID"
  }
]
```

### Create New Page

```bash
PUT /json/new
PUT /json/new?<url>
```

Creates a new page/tab with optional initial URL.

**Example:**

```bash
curl -X PUT -H "Host: localhost" http://headless-browser:9222/json/new?https://example.com
```

**Response:**

```json
{
  "id": "NEW_PAGE_ID",
  "type": "page",
  "title": "",
  "url": "https://example.com/",
  "webSocketDebuggerUrl": "ws://localhost/devtools/page/NEW_PAGE_ID"
}
```

### Activate Page

```bash
GET /json/activate/<page-id>
```

Brings a page to the foreground (primarily for headed mode).

**Example:**

```bash
curl -s -H "Host: localhost" http://headless-browser:9222/json/activate/PAGE_ID
```

### Close Page

```bash
DELETE /json/close/<page-id>
```

Closes a specific page/tab.

**Example:**

```bash
curl -X DELETE -H "Host: localhost" http://headless-browser:9222/json/close/PAGE_ID
```

**Response:**

```
Target is closing
```

### Get Protocol Definition

```bash
GET /json/protocol
```

Returns the complete CDP protocol definition (large response).

**Example:**

```bash
curl -s -H "Host: localhost" http://headless-browser:9222/json/protocol
```

## WebSocket URLs

HTTP endpoints return WebSocket URLs with `localhost` hostname. Replace with actual container name for Docker networking:

```
ws://localhost/devtools/page/ID  →  ws://headless-browser:9222/devtools/page/ID
```

## Connection Types

### Browser-Level Connection (Required for agent-browser)

```
ws://headless-browser:9222/devtools/browser/<BROWSER_ID>
```

- **Required** for `agent-browser connect`
- Controls browser-wide operations
- Creates/manages multiple pages
- Access to browser-level CDP domains

Get the browser WebSocket URL from `/json/version`:

```sh
curl -s -H "Host: localhost" http://headless-browser:9222/json/version | jq -r '.webSocketDebuggerUrl'
```

### Page-Level Connection (Direct CDP clients only)

```
ws://headless-browser:9222/devtools/page/<PAGE_ID>
```

- For direct CDP WebSocket clients (e.g., `wscat`, Puppeteer)
- Controls specific page/tab
- **Does not work** with `agent-browser connect`

## Error Responses

### Missing Host Header

```
Host header is specified and is not an IP address or localhost.
```

**Fix:** Add `-H "Host: localhost"` to request

### Invalid Method

```
Using unsafe HTTP verb GET to invoke /json/new. This action supports only PUT verb.
```

**Fix:** Use correct HTTP method (PUT, DELETE, etc.)

### Page Not Found

```
No such target id: PAGE_ID
```

**Fix:** Verify page ID from `/json` endpoint

## Docker Network Considerations

1. **Hostname Resolution**: Use container name (`headless-browser`) not `localhost`
2. **Port Exposure**: Port 9222 must be accessible within Docker network
3. **WebSocket Protocol**: Always use `ws://` not `wss://` for internal connections
4. **No TLS**: Internal Docker network typically uses plain HTTP/WebSocket

## Testing Connectivity

Quick connectivity test:

```bash
# Should return JSON with browser info
curl -s -H "Host: localhost" http://headless-browser:9222/json/version && echo "✓ Connected"
```

## Common Workflow

```bash
# 1. Verify connection
curl -s -H "Host: localhost" http://headless-browser:9222/json/version

# 2. Create page
PAGE=$(curl -s -X PUT -H "Host: localhost" http://headless-browser:9222/json/new?https://example.com)
PAGE_ID=$(echo $PAGE | grep -o '"id":"[^"]*"' | cut -d'"' -f4)

# 3. Connect with agent-browser
agent-browser connect ws://headless-browser:9222/devtools/page/$PAGE_ID

# 4. Cleanup when done
curl -s -X DELETE -H "Host: localhost" http://headless-browser:9222/json/close/$PAGE_ID
```

## Security Notes

- CDP provides full browser control - only expose on trusted networks
- No authentication by default - use network policies for access control
- Host header check prevents CSRF but not sophisticated attacks
- Consider `--remote-allow-origins` flag for production deployments
