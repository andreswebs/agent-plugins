#!/usr/bin/env bash

# Bug Report Generator (non-interactive)
# Requires: envsubst (from GNU gettext)
# Usage: create-bug-report.sh --title "Login fails" --severity Critical --priority P0 --os "macOS 14" --browser "Chrome 120" --build "1.2.3" --description "..." --expected "..." --actual "..."

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="${SCRIPT_DIR}/../assets"
TEMPLATE_NAME="standard"

list_templates() {
    echo "Available bug-report templates:"
    for f in "${ASSETS_DIR}"/bug-report-*.template.md; do
        name="$(basename "${f}" .template.md)"
        name="${name#bug-report-}"
        if [[ "${name}" = "${TEMPLATE_NAME}" ]]; then
            echo "  ${name} (default)"
        else
            echo "  ${name}"
        fi
    done
}

usage() {
    cat <<'EOF'
Usage: create-bug-report.sh [options]

Required:
  --title TEXT         Bug title (clear, specific)
  --severity LEVEL     Critical|High|Medium|Low
  --priority PRIORITY  P0|P1|P2|P3
  --os TEXT            Operating system (e.g., "macOS 14")
  --browser TEXT       Browser & version (e.g., "Chrome 120")
  --build TEXT         Build/version number
  --description TEXT   Brief description of the issue
  --expected TEXT      Expected behavior
  --actual TEXT        Actual behavior

Optional:
  --template NAME      Template to use (default: standard). Use --list-templates to see options
  --list-templates     List available templates and exit
  --id ID              Bug ID (auto-generated if omitted: BUG-YYYYMMDDHHMMSS)
  --device TEXT        Device (default: Desktop)
  --url TEXT           URL or page where bug occurs
  --steps TEXT         Reproduction steps (separate with '|')
  --console-errors TEXT  Console error messages
  --frequency TEXT     Always|Sometimes|Rare
  --user-impact TEXT   Estimated number of users affected
  --workaround TEXT    Available workaround description
  --test-case TEXT     Related test case ID
  --figma-url TEXT     Figma design link (for UI bugs)
  --first-noticed TEXT When the bug was first noticed
  --output-dir DIR     Output directory (default: current directory)

Example:
  create-bug-report.sh \
    --title "Login button unresponsive on mobile" \
    --severity High \
    --priority P1 \
    --os "iOS 17" \
    --browser "Safari 17" \
    --build "2.1.0-rc1" \
    --template quick \
    --description "Login button does not respond to taps on iPhone" \
    --expected "Button triggers authentication flow" \
    --actual "Nothing happens when button is tapped" \
    --steps "Open app on iPhone|Tap Login button|Observe no response" \
    --frequency Always \
    --output-dir ./bugs
EOF
    exit 1
}

if ! command -v envsubst >/dev/null 2>&1; then
    echo "Error: envsubst is required but not found. Install GNU gettext." >&2
    exit 1
fi

# Defaults
BUG_TITLE="" SEVERITY="" PRIORITY="" OS_NAME="" BROWSER="" BUILD=""
DESCRIPTION="" EXPECTED="" ACTUAL=""
BUG_ID="" DEVICE="" URL="" STEPS_RAW="" CONSOLE_ERRORS="" FREQUENCY=""
USER_IMPACT="" WORKAROUND="" TEST_CASE="" FIGMA_URL="" FIRST_NOTICED=""
OUTPUT_DIR="."

while [[ $# -gt 0 ]]; do
    case "$1" in
        --template) TEMPLATE_NAME="$2"; shift 2 ;;
        --list-templates) list_templates; exit 0 ;;
        --title) BUG_TITLE="$2"; shift 2 ;;
        --severity) SEVERITY="$2"; shift 2 ;;
        --priority) PRIORITY="$2"; shift 2 ;;
        --os) OS_NAME="$2"; shift 2 ;;
        --browser) BROWSER="$2"; shift 2 ;;
        --build) BUILD="$2"; shift 2 ;;
        --description) DESCRIPTION="$2"; shift 2 ;;
        --expected) EXPECTED="$2"; shift 2 ;;
        --actual) ACTUAL="$2"; shift 2 ;;
        --id) BUG_ID="$2"; shift 2 ;;
        --device) DEVICE="$2"; shift 2 ;;
        --url) URL="$2"; shift 2 ;;
        --steps) STEPS_RAW="$2"; shift 2 ;;
        --console-errors) CONSOLE_ERRORS="$2"; shift 2 ;;
        --frequency) FREQUENCY="$2"; shift 2 ;;
        --user-impact) USER_IMPACT="$2"; shift 2 ;;
        --workaround) WORKAROUND="$2"; shift 2 ;;
        --test-case) TEST_CASE="$2"; shift 2 ;;
        --figma-url) FIGMA_URL="$2"; shift 2 ;;
        --first-noticed) FIRST_NOTICED="$2"; shift 2 ;;
        --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
        --help|-h) usage ;;
        *) echo "Unknown option: $1" >&2; usage ;;
    esac
done

# Validate required fields
missing=()
[[ -z "${BUG_TITLE}" ]] && missing+=("--title")
[[ -z "${SEVERITY}" ]] && missing+=("--severity")
[[ -z "${PRIORITY}" ]] && missing+=("--priority")
[[ -z "${OS_NAME}" ]] && missing+=("--os")
[[ -z "${BROWSER}" ]] && missing+=("--browser")
[[ -z "${BUILD}" ]] && missing+=("--build")
[[ -z "${DESCRIPTION}" ]] && missing+=("--description")
[[ -z "${EXPECTED}" ]] && missing+=("--expected")
[[ -z "${ACTUAL}" ]] && missing+=("--actual")

if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Error: Missing required arguments: ${missing[*]}" >&2
    usage
fi

# Resolve template path
TEMPLATE="${ASSETS_DIR}/bug-report-${TEMPLATE_NAME}.template.md"
if [[ ! -f "${TEMPLATE}" ]]; then
    echo "Error: Template not found: ${TEMPLATE}" >&2
    list_templates >&2
    exit 1
fi

case "${SEVERITY}" in
    Critical|High|Medium|Low) ;;
    *) echo "Error: Invalid severity '${SEVERITY}'. Use Critical|High|Medium|Low" >&2; exit 1 ;;
esac

case "${PRIORITY}" in
    P0|P1|P2|P3) ;;
    *) echo "Error: Invalid priority '${PRIORITY}'. Use P0|P1|P2|P3" >&2; exit 1 ;;
esac

# Auto-generate ID if not provided
if [[ -z "${BUG_ID}" ]]; then
    BUG_ID="BUG-$(date +%Y%m%d%H%M%S)"
fi

# Format steps from pipe-delimited string
REPRO_STEPS=""
if [[ -n "${STEPS_RAW}" ]]; then
    IFS='|' read -ra steps <<< "${STEPS_RAW}"
    step_num=1
    for step in "${steps[@]}"; do
        REPRO_STEPS+="${step_num}. ${step}"$'\n'
        ((step_num++))
    done
else
    REPRO_STEPS="_No steps specified — fill in before submission_"
fi

# Set defaults for optional fields
REPORTED_DATE="$(date +%Y-%m-%d)"
DEVICE="${DEVICE:-Desktop}"
URL="${URL:-N/A}"
FREQUENCY="${FREQUENCY:-Unknown}"
USER_IMPACT="${USER_IMPACT:-Unknown}"
WORKAROUND="${WORKAROUND:-None available}"

# Build additional context section from optional fields
ADDITIONAL_CONTEXT=""
if [[ -n "${CONSOLE_ERRORS}" ]]; then
    ADDITIONAL_CONTEXT+="**Console Errors:**
\`\`\`
${CONSOLE_ERRORS}
\`\`\`
"
fi
[[ -n "${FIGMA_URL}" ]] && ADDITIONAL_CONTEXT+="**Figma Design:** ${FIGMA_URL}"$'\n'
[[ -n "${TEST_CASE}" ]] && ADDITIONAL_CONTEXT+="**Related Test Case:** ${TEST_CASE}"$'\n'
[[ -n "${FIRST_NOTICED}" ]] && ADDITIONAL_CONTEXT+="**First Noticed:** ${FIRST_NOTICED}"$'\n'

if [[ -z "${ADDITIONAL_CONTEXT}" ]]; then
    ADDITIONAL_CONTEXT="_None_"
fi

mkdir -p "${OUTPUT_DIR}"

FILENAME="${BUG_ID}.md"
FILENAME="${FILENAME//[^a-zA-Z0-9._-]/}"
OUTPUT_FILE="${OUTPUT_DIR}/${FILENAME}"

export BUG_ID BUG_TITLE SEVERITY PRIORITY REPORTED_DATE
export OS_NAME BROWSER DEVICE BUILD URL
export DESCRIPTION REPRO_STEPS EXPECTED ACTUAL
export FREQUENCY USER_IMPACT WORKAROUND ADDITIONAL_CONTEXT

VARS='${BUG_ID} ${BUG_TITLE} ${SEVERITY} ${PRIORITY} ${REPORTED_DATE}'
VARS+=' ${OS_NAME} ${BROWSER} ${DEVICE} ${BUILD} ${URL}'
VARS+=' ${DESCRIPTION} ${REPRO_STEPS} ${EXPECTED} ${ACTUAL}'
VARS+=' ${FREQUENCY} ${USER_IMPACT} ${WORKAROUND} ${ADDITIONAL_CONTEXT}'

envsubst "${VARS}" < "${TEMPLATE}" > "${OUTPUT_FILE}"

echo "${OUTPUT_FILE}"
