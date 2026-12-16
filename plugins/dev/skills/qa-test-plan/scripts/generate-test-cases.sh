#!/usr/bin/env bash

# Test Case Generator (non-interactive)
# Requires: envsubst (from GNU gettext)
# Usage: generate-test-cases.sh --id TC-LOGIN-001 --title "Valid Login" --priority P0 --type Functional --objective "..." [options]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ASSETS_DIR="${SCRIPT_DIR}/../assets"
TEMPLATE_NAME="standard"

list_templates() {
    echo "Available test-case templates:"
    for f in "${ASSETS_DIR}"/test-case-*.template.md; do
        name="$(basename "${f}" .template.md)"
        name="${name#test-case-}"
        if [[ "${name}" = "${TEMPLATE_NAME}" ]]; then
            echo "  ${name} (default)"
        else
            echo "  ${name}"
        fi
    done
}

usage() {
    cat <<'EOF'
Usage: generate-test-cases.sh [options]

Required:
  --id ID              Test case ID (e.g., TC-LOGIN-001)
  --title TITLE        Test case title
  --priority PRIORITY  P0|P1|P2|P3
  --type TYPE          Functional|UI|Integration|Regression|Performance|Security
  --objective TEXT     What this test validates

Optional:
  --template NAME      Template to use (default: standard). Use --list-templates to see options
  --list-templates     List available templates and exit
  --time MINUTES       Estimated test time
  --why TEXT           Why this test is important
  --preconditions TEXT Preconditions (separate multiple with '|')
  --steps TEXT         Steps as 'action::expected|action::expected|...'
  --test-data TEXT     Test data description
  --edge-cases TEXT    Edge cases or variations
  --related TEXT       Related test case IDs
  --notes TEXT         Additional notes
  --figma-url URL     Figma design URL (for UI tests)
  --visual-checks TEXT Visual elements to validate (for UI tests)
  --output-dir DIR     Output directory (default: current directory)

Example:
  generate-test-cases.sh \
    --id TC-LOGIN-001 \
    --title "Valid User Login" \
    --priority P0 \
    --type Functional \
    --template functional \
    --objective "Verify users can login with valid credentials" \
    --preconditions "User account exists|Browser cookies cleared" \
    --steps "Navigate to /login::Login page displays|Enter credentials::Fields accept input|Click Login::User redirected to /dashboard" \
    --output-dir ./test-cases
EOF
    exit 1
}

if ! command -v envsubst >/dev/null 2>&1; then
    echo "Error: envsubst is required but not found. Install GNU gettext." >&2
    exit 1
fi

# Defaults
TC_ID="" TC_TITLE="" PRIORITY="" TEST_TYPE="" OBJECTIVE=""
EST_TIME="" WHY_IMPORTANT="" PRECONDITIONS_RAW="" STEPS_RAW=""
TEST_DATA="" EDGE_CASES="" RELATED_TCS="" NOTES=""
FIGMA_URL="" VISUAL_CHECKS="" OUTPUT_DIR="."

while [[ $# -gt 0 ]]; do
    case "$1" in
        --template) TEMPLATE_NAME="$2"; shift 2 ;;
        --list-templates) list_templates; exit 0 ;;
        --id) TC_ID="$2"; shift 2 ;;
        --title) TC_TITLE="$2"; shift 2 ;;
        --priority) PRIORITY="$2"; shift 2 ;;
        --type) TEST_TYPE="$2"; shift 2 ;;
        --objective) OBJECTIVE="$2"; shift 2 ;;
        --time) EST_TIME="$2"; shift 2 ;;
        --why) WHY_IMPORTANT="$2"; shift 2 ;;
        --preconditions) PRECONDITIONS_RAW="$2"; shift 2 ;;
        --steps) STEPS_RAW="$2"; shift 2 ;;
        --test-data) TEST_DATA="$2"; shift 2 ;;
        --edge-cases) EDGE_CASES="$2"; shift 2 ;;
        --related) RELATED_TCS="$2"; shift 2 ;;
        --notes) NOTES="$2"; shift 2 ;;
        --figma-url) FIGMA_URL="$2"; shift 2 ;;
        --visual-checks) VISUAL_CHECKS="$2"; shift 2 ;;
        --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
        --help|-h) usage ;;
        *) echo "Unknown option: $1" >&2; usage ;;
    esac
done

# Validate required fields
missing=()
[[ -z "${TC_ID}" ]] && missing+=("--id")
[[ -z "${TC_TITLE}" ]] && missing+=("--title")
[[ -z "${PRIORITY}" ]] && missing+=("--priority")
[[ -z "${TEST_TYPE}" ]] && missing+=("--type")
[[ -z "${OBJECTIVE}" ]] && missing+=("--objective")

if [[ ${#missing[@]} -gt 0 ]]; then
    echo "Error: Missing required arguments: ${missing[*]}" >&2
    usage
fi

# Resolve template path
TEMPLATE="${ASSETS_DIR}/test-case-${TEMPLATE_NAME}.template.md"
if [[ ! -f "${TEMPLATE}" ]]; then
    echo "Error: Template not found: ${TEMPLATE}" >&2
    list_templates >&2
    exit 1
fi

case "${PRIORITY}" in
    P0) PRIORITY_LABEL="P0 (Critical)" ;;
    P1) PRIORITY_LABEL="P1 (High)" ;;
    P2) PRIORITY_LABEL="P2 (Medium)" ;;
    P3) PRIORITY_LABEL="P3 (Low)" ;;
    *) echo "Error: Invalid priority '${PRIORITY}'. Use P0|P1|P2|P3" >&2; exit 1 ;;
esac

case "${TEST_TYPE}" in
    Functional|UI|Integration|Regression|Performance|Security) ;;
    *) echo "Error: Invalid type '${TEST_TYPE}'. Use Functional|UI|Integration|Regression|Performance|Security" >&2; exit 1 ;;
esac

# Format preconditions from pipe-delimited string
PRECONDITIONS=""
if [[ -n "${PRECONDITIONS_RAW}" ]]; then
    IFS='|' read -ra items <<< "${PRECONDITIONS_RAW}"
    for item in "${items[@]}"; do
        PRECONDITIONS+="- ${item}"$'\n'
    done
else
    PRECONDITIONS="_No preconditions specified_"
fi

# Format steps from 'action::expected|action::expected' string
TEST_STEPS=""
if [[ -n "${STEPS_RAW}" ]]; then
    IFS='|' read -ra steps <<< "${STEPS_RAW}"
    step_num=1
    for step in "${steps[@]}"; do
        action="${step%%::*}"
        expected="${step#*::}"
        TEST_STEPS+="${step_num}. ${action}"$'\n'
        TEST_STEPS+="   **Expected:** ${expected}"$'\n'$'\n'
        ((step_num++))
    done
else
    TEST_STEPS="_No steps specified — fill in before execution_"
fi

# Set defaults for optional fields
EST_TIME="${EST_TIME:-TBD}"
CREATED_DATE="$(date +%Y-%m-%d)"
TEST_DATA="${TEST_DATA:-No specific test data required}"
EDGE_CASES="${EDGE_CASES:-Consider boundary values, null inputs, special characters, concurrent users}"
RELATED_TCS="${RELATED_TCS:-None}"
NOTES="${NOTES:-_None_}"

# Build optional sections
WHY_SECTION=""
if [[ -n "${WHY_IMPORTANT}" ]]; then
    WHY_SECTION="**Why this matters:** ${WHY_IMPORTANT}"
fi

FIGMA_SECTION=""
if [[ "${TEST_TYPE}" = "UI" ]] && [[ -n "${FIGMA_URL}" ]]; then
    FIGMA_SECTION="## Visual Validation (Figma)

**Design Reference:** ${FIGMA_URL}

**Elements to validate:**
${VISUAL_CHECKS:-_Specify visual elements to check_}

**Verification checklist:**
- [ ] Layout matches Figma design
- [ ] Spacing (padding/margins) accurate
- [ ] Typography (font, size, weight, color) correct
- [ ] Colors match design system
- [ ] Component states (hover, active, disabled) implemented
- [ ] Responsive behavior as designed

---
"
fi

mkdir -p "${OUTPUT_DIR}"

FILENAME="${TC_ID}.md"
FILENAME="${FILENAME//[^a-zA-Z0-9._-]/}"
OUTPUT_FILE="${OUTPUT_DIR}/${FILENAME}"

export TC_ID TC_TITLE PRIORITY_LABEL TEST_TYPE EST_TIME CREATED_DATE
export OBJECTIVE WHY_SECTION PRECONDITIONS TEST_STEPS TEST_DATA
export FIGMA_SECTION EDGE_CASES RELATED_TCS NOTES

VARS='${TC_ID} ${TC_TITLE} ${PRIORITY_LABEL} ${TEST_TYPE} ${EST_TIME} ${CREATED_DATE}'
VARS+=' ${OBJECTIVE} ${WHY_SECTION} ${PRECONDITIONS} ${TEST_STEPS} ${TEST_DATA}'
VARS+=' ${FIGMA_SECTION} ${EDGE_CASES} ${RELATED_TCS} ${NOTES}'

envsubst "${VARS}" < "${TEMPLATE}" > "${OUTPUT_FILE}"

echo "${OUTPUT_FILE}"
