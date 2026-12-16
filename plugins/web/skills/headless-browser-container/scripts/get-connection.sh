#!/usr/bin/env bash
# Helper script to get browser connection details

set -o errexit -o nounset -o pipefail

BROWSER_HOST="${BROWSER_HOST:-headless-browser}"
BROWSER_PORT="${BROWSER_PORT:-9222}"

usage() {
    cat <<EOF >&2
Usage: $0

Get connection details for headless browser in Docker network.

Environment Variables:
  BROWSER_HOST Browser container hostname (default: headless-browser)
  BROWSER_PORT CDP port (default: 9222)

Outputs JSON with:
  - browser_url: Browser-level WebSocket URL
  - connect_command: Ready-to-use agent-browser connect command

Example:
  $0
  BROWSER_HOST=chrome $0
EOF
    exit 1
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
fi

if ! command -v jq > /dev/null 2>&1; then
    echo "Error: jq is required but not installed" >&2
    exit 1
fi

# Rewrite WebSocket URLs to use BROWSER_HOST:BROWSER_PORT
# Chrome may return localhost with or without port depending on Host header
rewrite_ws_url() {
    local url="$1"
    echo "${url}" | sed -E "s|//localhost(:[0-9]+)?/|//${BROWSER_HOST}:${BROWSER_PORT}/|"
}

# Check browser connectivity
if ! curl -s -f -H "Host: localhost" "http://${BROWSER_HOST}:${BROWSER_PORT}/json/version" > /dev/null 2>&1; then
    echo "Error: Cannot connect to browser at ${BROWSER_HOST}:${BROWSER_PORT}" >&2
    echo "Ensure the browser container is running and accessible on the network" >&2
    exit 1
fi

# Get browser version info
BROWSER_INFO=$(curl -s -H "Host: localhost" "http://${BROWSER_HOST}:${BROWSER_PORT}/json/version")
BROWSER_WS=$(rewrite_ws_url "$(echo "${BROWSER_INFO}" | jq -r '.webSocketDebuggerUrl')")
BROWSER_VERSION=$(echo "${BROWSER_INFO}" | jq -r '.Browser')

# Output JSON result
jq -n \
  --arg host "${BROWSER_HOST}" \
  --argjson port "${BROWSER_PORT}" \
  --arg browser_version "${BROWSER_VERSION}" \
  --arg browser_url "${BROWSER_WS}" \
  --arg connect_cmd "agent-browser connect ${BROWSER_WS}" \
  '{
    browser_host: $host,
    browser_port: $port,
    browser_version: $browser_version,
    browser_url: $browser_url,
    connect_command: $connect_cmd
  }'
