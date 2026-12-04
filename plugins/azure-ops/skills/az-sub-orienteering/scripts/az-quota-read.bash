#!/usr/bin/env bash
#
# az-quota-read - what a subscription allows in a region, before building there.
#
# Read-only. Reads the offer type, provider registrations, role assignments
# and recent quota events once, then per region the usage against limit of the
# services below and the virtual machine sizes closed to the subscription.
# Saves every response, writes extracts that are safe to keep in a shared
# record, and renders one limits.md per region.
#
# It never calls `az quota`: that needs Microsoft.Quota registered and does not
# answer for every service, so each provider's own usages endpoint is the
# reading of record.
#
# Exit status:
#   0  every call was read
#   1  usage error, missing dependency, or the subscription could not be resolved
#   2  the reports were written, but some calls failed (listed in each report)

set -o errexit
set -o nounset
set -o pipefail

AZSD_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
readonly AZSD_SCRIPT_DIR

AZSD_SUBSCRIPTION_ID="${AZURE_SUBSCRIPTION_ID:-}"
AZSD_OUTPUT_DIR=""
AZSD_LIB_DIR="${AZSD_LIB_DIR:-${AZSD_SCRIPT_DIR}/lib}"

AZQ_REGIONS=""
AZQ_SIZES=""
AZQ_PROVIDERS=""
AZQ_ACTIVITY_OFFSET="2d"

readonly AZQ_ACTIVITY_MAX_EVENTS=5000
readonly AZQ_FIXED_PROVIDERS="Microsoft.Web,Microsoft.Compute,Microsoft.Network,Microsoft.Storage,Microsoft.Sql,Microsoft.ContainerInstance,Microsoft.Quota"
readonly AZQ_SUBSCRIPTION_API="2022-12-01"
# 2023-12-01 answers MethodNotAllowed on the Microsoft.Web usages endpoint.
readonly AZQ_WEB_API="2024-11-01"
readonly AZQ_SQL_API="2023-08-01"
readonly AZQ_ACI_API="2023-05-01"
readonly AZQ_EXIT_PARTIAL=2

AZQ_SUB_DIR=""
AZQ_REGIONS_DONE=0

function usage() {
    cat >&2 <<'EOF'
az-quota-read - read-only reading of a subscription's limits in a region

Usage:
  az-quota-read.bash --region REGION[,REGION...] [options]
  az-quota-read.bash --help | -h

Options:
  --region, -r REGION[,REGION...]
    Region names as the CLI spells them (eastus2). Required

  --subscription, -s ID
    Subscription to read. Default: AZURE_SUBSCRIPTION_ID, else the az CLI default

  --sizes SIZE[,SIZE...]
    Virtual machine sizes the design names (Standard_D2s_v5). Each gets a row
    saying whether it is available, closed in the region, or closed in some zones

  --providers NAMESPACE[,NAMESPACE...]
    Resource providers the design needs beyond the ones read here
    (Microsoft.Fabric). Each gets its registration state and regional offer

  --activity-offset SPAN
    How far back the activity log is read, as the CLI spells it. Default: 2d

  --output-dir, -o DIR
    Where subscription/ and <region>/ are written.
    Default: ./.local/tmp/az-sub-discovery/<subscription-id>/quota

Environment:
  AZSD_AZ_TIMEOUT   seconds allowed per az call (default 120)
  AZSD_LOG_LEVEL    trace|debug|info|warn|error (default info)
EOF
}

function die_usage() {
    echo "$(basename "${0}"): ${*}" >&2
    echo "try --help" >&2
    exit 1
}

function parse_arguments() {
    while [ "${#}" -gt 0 ]; do
        local key="${1}"
        case "${key}" in
        --help | -h)
            usage
            exit 0
            ;;
        --region | -r)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZQ_REGIONS="${2}"
            shift 2
            ;;
        --subscription | -s)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZSD_SUBSCRIPTION_ID="${2}"
            shift 2
            ;;
        --sizes)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZQ_SIZES="${2}"
            shift 2
            ;;
        --providers)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZQ_PROVIDERS="${2}"
            shift 2
            ;;
        --activity-offset)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZQ_ACTIVITY_OFFSET="${2}"
            shift 2
            ;;
        --output-dir | -o)
            [ "${#}" -ge 2 ] || die_usage "${key} requires a value"
            AZSD_OUTPUT_DIR="${2}"
            shift 2
            ;;
        -?*)
            die_usage "invalid option: ${key}"
            ;;
        *)
            die_usage "invalid argument: ${key}"
            ;;
        esac
    done
}

# Every value below ends up in a URL, a file name or a jq argument, so each is
# held to the character set Azure itself allows for it.
function validate_arguments() {
    [ -n "${AZQ_REGIONS}" ] || die_usage "--region is required"
    [[ "${AZQ_REGIONS}" =~ ^[a-z0-9]+(,[a-z0-9]+)*$ ]] ||
        die_usage "--region takes lower-case region names separated by commas: ${AZQ_REGIONS}"
    [ -z "${AZQ_SIZES}" ] || [[ "${AZQ_SIZES}" =~ ^[A-Za-z0-9_]+(,[A-Za-z0-9_]+)*$ ]] ||
        die_usage "--sizes takes size names separated by commas: ${AZQ_SIZES}"
    [ -z "${AZQ_PROVIDERS}" ] || [[ "${AZQ_PROVIDERS}" =~ ^[A-Za-z0-9.]+(,[A-Za-z0-9.]+)*$ ]] ||
        die_usage "--providers takes namespaces separated by commas: ${AZQ_PROVIDERS}"
    [[ "${AZQ_ACTIVITY_OFFSET}" =~ ^[0-9]+[dhm]$ ]] ||
        die_usage "--activity-offset takes a span such as 2d or 36h: ${AZQ_ACTIVITY_OFFSET}"
}

function check_dependencies() {
    if ((BASH_VERSINFO[0] < 4)); then
        echo "bash 4.0 or higher is required (macOS ships 3.2; brew install bash)" >&2
        return 1
    fi

    local missing=()
    local cmd
    for cmd in az jq realpath; do
        if ! command -v "${cmd}" >/dev/null 2>&1; then
            missing+=("${cmd}")
        fi
    done
    if ! command -v timeout >/dev/null 2>&1 && ! command -v gtimeout >/dev/null 2>&1; then
        missing+=("timeout (GNU coreutils)")
    fi
    if [ "${#missing[@]}" -gt 0 ]; then
        echo "missing required commands:" >&2
        local m
        for m in "${missing[@]}"; do
            echo "  - ${m}" >&2
        done
        return 1
    fi

    local realpath_help
    realpath_help="$(realpath --help 2>&1 || true)"
    if ! grep -q -- --canonicalize-missing <<<"${realpath_help}"; then
        echo "GNU realpath required (brew install coreutils, put gnubin first on PATH)" >&2
        return 1
    fi
    return 0
}

function resolve_subscription() {
    if [ -z "${AZSD_SUBSCRIPTION_ID}" ]; then
        if ! AZSD_SUBSCRIPTION_ID=$(az account show --query id --output tsv 2>/dev/null); then
            log_error "no subscription given and 'az account show' failed; run az login or pass --subscription"
            return 1
        fi
    fi
    if ! is_guid "${AZSD_SUBSCRIPTION_ID}"; then
        log_error "subscription id is not a GUID: ${AZSD_SUBSCRIPTION_ID}"
        return 1
    fi
    return 0
}

function resolve_output_dir() {
    local dir="${AZSD_OUTPUT_DIR:-${PWD}/.local/tmp/az-sub-discovery/${AZSD_SUBSCRIPTION_ID}/quota}"
    if ! AZSD_OUTPUT_DIR=$(realpath --canonicalize-missing --quiet "${dir}"); then
        log_error "cannot resolve output dir: ${dir}"
        return 1
    fi
    AZQ_SUB_DIR="${AZSD_OUTPUT_DIR}/subscription"
    mkdir -p "${AZSD_OUTPUT_DIR}"
}

# Empties DIR so its contents describe one run: a stale .err reads as a live
# refusal. Refuses anything that is not a directory under this run's output.
function fresh_dir() {
    local dir="${1}"
    if [ -n "${AZSD_OUTPUT_DIR}" ] && [[ "${dir}" == "${AZSD_OUTPUT_DIR}/"* ]] && [ -d "${dir}" ]; then
        rm -rf -- "${dir}"
    fi
    mkdir -p "${dir}"
}

function shutdown() {
    local -r signal="${1}"
    log_warn "received ${signal} after ${AZQ_REGIONS_DONE} region(s); reports of unfinished regions are missing or stale"
    case "${signal}" in
    SIGINT) exit 130 ;;
    SIGTERM) exit 143 ;;
    *) exit 1 ;;
    esac
}

# ---------------------------------------------------------------------------
# subscription-wide readings, taken once

function read_offer() {
    az_rest_json subscription GET \
        "https://management.azure.com/subscriptions/${AZSD_SUBSCRIPTION_ID}?api-version=${AZQ_SUBSCRIPTION_API}" || true
}

function read_providers() {
    run_az_json providers provider list || true
}

function read_role_assignments() {
    run_az_json role-assignments role assignment list \
        --scope "/subscriptions/${AZSD_SUBSCRIPTION_ID}" --include-inherited || true
}

# --offset, not --start-time: a start time a week back has been seen to return
# a handful of events from a subscription that held over a thousand.
function read_activity() {
    run_az_json activity monitor activity-log list \
        --offset "${AZQ_ACTIVITY_OFFSET}" --max-events "${AZQ_ACTIVITY_MAX_EVENTS}" || true
}

function write_extract() {
    local program="${1}"
    local source="${2}"
    local dest="${3}"
    if ! jq --from-file "${AZSD_LIB_DIR}/${program}" "${source}" >"${dest}" 2>/dev/null; then
        log_warn "extract failed for ${source}"
        echo "[]" >"${dest}"
    fi
}

function read_subscription_wide() {
    AZSD_MODULE="subscription"
    AZSD_RAW_DIR="${AZQ_SUB_DIR}/raw"
    fresh_dir "${AZSD_RAW_DIR}"
    fresh_dir "${AZQ_SUB_DIR}/extract"

    # resolve_provenance wrote the caller's own roles under the sweep's layout.
    local run_dir="${AZSD_OUTPUT_DIR}/raw/_run"
    if [ -d "${run_dir}" ]; then
        find "${run_dir}" -maxdepth 1 -type f -name 'caller-roles.json*' -exec mv -f -- {} "${AZSD_RAW_DIR}/" \;
        rm -rf -- "${run_dir}"
        rmdir -- "${AZSD_OUTPUT_DIR}/raw" 2>/dev/null || true
    fi

    log_info "==> subscription"
    read_offer
    read_providers
    read_role_assignments
    read_activity

    write_extract quota-roles-extract.jq "${AZSD_RAW_DIR}/role-assignments.json" "${AZQ_SUB_DIR}/extract/role-assignments.json"
    write_extract quota-activity-extract.jq "${AZSD_RAW_DIR}/activity.json" "${AZQ_SUB_DIR}/extract/activity.json"
}

# ---------------------------------------------------------------------------
# per-region readings, one function per service

function read_web() {
    az_rest_json web-usages GET \
        "https://management.azure.com/subscriptions/${AZSD_SUBSCRIPTION_ID}/providers/Microsoft.Web/locations/${1}/usages?api-version=${AZQ_WEB_API}" || true
}

function read_vm_usage() {
    run_az_json vm-usage vm list-usage --location "${1}" || true
}

function read_vm_skus() {
    run_az_json vm-skus vm list-skus --location "${1}" --all --resource-type virtualMachines || true
}

function read_network() {
    run_az_json network-usage network list-usages --location "${1}" || true
}

function read_storage() {
    run_az_json storage-usage storage account show-usage --location "${1}" || true
}

function read_sql() {
    az_rest_json sql-usages GET \
        "https://management.azure.com/subscriptions/${AZSD_SUBSCRIPTION_ID}/providers/Microsoft.Sql/locations/${1}/usages?api-version=${AZQ_SQL_API}" || true
}

function read_aci() {
    az_rest_json aci-usages GET \
        "https://management.azure.com/subscriptions/${AZSD_SUBSCRIPTION_ID}/providers/Microsoft.ContainerInstance/locations/${1}/usages?api-version=${AZQ_ACI_API}" || true
}

function read_region() {
    local -r region="${1}"
    local -r region_dir="${AZSD_OUTPUT_DIR}/${region}"
    AZSD_MODULE="${region}"
    AZSD_RAW_DIR="${region_dir}/raw"
    fresh_dir "${AZSD_RAW_DIR}"
    fresh_dir "${region_dir}/extract"

    log_info "==> ${region}"
    read_web "${region}"
    read_vm_usage "${region}"
    read_vm_skus "${region}"
    read_network "${region}"
    read_storage "${region}"
    read_sql "${region}"
    read_aci "${region}"

    write_extract quota-sku-extract.jq "${AZSD_RAW_DIR}/vm-skus.json" "${region_dir}/extract/vm-skus-restrictions.json"
}

# ---------------------------------------------------------------------------
# rendering

function provider_state() {
    local -r namespace="${1}"
    local -r providers="${AZQ_SUB_DIR}/raw/providers.json"
    if [ -e "${providers}.err" ]; then
        echo "unknown"
        return 0
    fi
    jq --raw-output --arg ns "${namespace}" \
        '[.[]? | select((.namespace // "") | ascii_downcase == ($ns | ascii_downcase)) | .registrationState] | .[0] // "unknown"' \
        "${providers}" 2>/dev/null || echo "unknown"
}

function emit_provider_caveat() {
    local -r namespace="${1}"
    local state
    state="$(provider_state "${namespace}")"
    case "${state}" in
    Registered) ;;
    unknown)
        emit "_Registration state of \`${namespace}\` is unknown, so the limits below may be those of an unregistered provider._"
        emit ""
        ;;
    *)
        emit "**Provider \`${namespace}\` is ${state}.** A limit read from an unregistered provider is not the limit the subscription gets once it is registered: read again after registration."
        emit ""
        ;;
    esac
}

function emit_usage_section() {
    local -r title="${1}"
    local -r namespace="${2}"
    local -r file="${3}"
    emit_section "${title}"
    emit_provider_caveat "${namespace}"
    emit_table_from "${file}" "Limit name|Key|Used|Limit" "quota-usage-rows.jq"
}

function emit_header() {
    local -r region="${1}"
    archive_previous "${AZSD_REPORT_FILE}" "${region}/limits.md"
    {
        echo "# Limits in ${region}"
        echo
        echo "- **Subscription:** \`${AZSD_SUBSCRIPTION_ID}\` (${AZSD_SUBSCRIPTION_NAME})"
        echo "- **Region:** \`${region}\`"
        echo "- **Generated:** $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
        echo "- **Provenance:** $(provenance_line)"
        echo "- **Raw JSON:** \`raw/\` here and \`../subscription/raw/\`, as fetched: not for a shared record"
        echo "- **Extracts:** \`extract/\` here and \`../subscription/extract/\`, safe to keep"
        echo
        echo "Every reading is what the API displays. A displayed limit is proven usable"
        echo "only by a successful creation; a deployment error states the enforced limit."
    } >"${AZSD_REPORT_FILE}"
}

function emit_offer() {
    local -r file="${AZQ_SUB_DIR}/raw/subscription.json"
    emit_section "Offer"
    emit_if_unread "${file}" && return 0
    emit_table "${file}" "Offer type (quotaId)|State|Spending limit" \
        '[(.subscriptionPolicies.quotaId // "-"), (.state // "-"), (.subscriptionPolicies.spendingLimit // "-")]'
    emit ""
    emit "Published default limits are stated per offer type, and are not this subscription's limits."
}

function emit_providers() {
    local -r region="${1}"
    local -r file="${AZQ_SUB_DIR}/raw/providers.json"
    emit_section "Resource providers"
    emit_table_from "${file}" "Namespace|Registration|Regional resource types offered here|Limit" \
        "quota-provider-rows.jq" --arg fixed "${AZQ_FIXED_PROVIDERS}" --arg named "${AZQ_PROVIDERS}" --arg region "${region}"
    if [ -z "${AZQ_PROVIDERS}" ]; then
        emit ""
        emit "No other provider was named: pass \`--providers\` for each namespace the design needs beyond these."
    fi
}

function emit_web() {
    local -r file="${AZSD_RAW_DIR}/web-usages.json"
    emit_usage_section "App Service" "Microsoft.Web" "${file}"
    [ -e "${file}.err" ] && return 0
    emit ""
    local total
    total="$(jq --raw-output \
        '[(.value // .)[]? | select((.name.value // "") == "*")] | .[0] | if . == null then "" else "used \(.currentValue) of limit \(.limit)" end' \
        "${file}" 2>/dev/null || true)"
    if [ -n "${total}" ]; then
        emit "**Total Regional VMs (\`*\`): ${total}.** App Service applies both this row and the size's own row, and the lower one decides. An increase is requested for the size, never for this row."
    else
        emit "_The endpoint returned no \`*\` row (Total Regional VMs) for this region._"
    fi
}

function emit_sizes() {
    local -r region_dir="${1}"
    local -r raw="${AZSD_RAW_DIR}/vm-skus.json"
    local -r extract="${region_dir}/extract/vm-skus-restrictions.json"
    emit_section "Virtual machine sizes closed to the subscription"
    emit_provider_caveat "Microsoft.Compute"
    emit_if_unread "${raw}" && return 0
    emit "A size restriction is not processor quota: raising a family's cores does not lift it."
    emit ""
    emit_table "${extract}" "Sizes offered|Closed in the region|Closed in some zones only" \
        '[length, (map(select(any(.restrictions[]; .type == "Location"))) | length), (map(select((any(.restrictions[]; .type == "Location") | not) and any(.restrictions[]; .type == "Zone"))) | length)]'
    emit ""
    if [ -z "${AZQ_SIZES}" ]; then
        emit "_(no size named: pass \`--sizes\` to check each size the design names)_"
        return 0
    fi
    emit_table_from "${extract}" "Size|Family|In this subscription" "quota-size-rows.jq" --arg sizes "${AZQ_SIZES}"
}

function emit_activity() {
    local -r raw="${AZQ_SUB_DIR}/raw/activity.json"
    local -r extract="${AZQ_SUB_DIR}/extract/activity.json"
    emit_section "Quota requests, registrations and failed writes in the activity log"
    emit_if_unread "${raw}" && return 0
    local fetched
    fetched="$(json_count "${raw}")"
    emit "- **Window:** last ${AZQ_ACTIVITY_OFFSET}, whole subscription"
    emit "- **Events fetched:** ${fetched} (cap ${AZQ_ACTIVITY_MAX_EVENTS})"
    if [ "${fetched}" -ge "${AZQ_ACTIVITY_MAX_EVENTS}" ]; then
        emit "- **The cap was reached:** older events in the window are missing; narrow \`--activity-offset\`."
    fi
    emit ""
    emit "A count far below what the subscription is known to have done means the log under-returned, not that nothing happened."
    emit ""
    emit_table "${extract}" "Time|Operation|Status|Caller|Resource|Message" \
        '.[:50][] | [.time, .operation, .status, .caller, (.resource | split("/") | .[-2:] | join("/")), ((.message // "-") | .[:160])]'
}

function emit_roles() {
    local -r raw="${AZQ_SUB_DIR}/raw/role-assignments.json"
    local -r extract="${AZQ_SUB_DIR}/extract/role-assignments.json"
    emit_section "Who can register a provider"
    emit_if_unread "${raw}" && return 0
    emit "Built-in roles that include provider registration, at the subscription or inherited. A custom role can carry it too; those are in the raw file."
    emit ""
    emit_table "${extract}" "Role|Kind of principal|Assigned at|Assignments" \
        '.[] | select(.role | IN("Owner", "Contributor")) | [.role, .principalType, .scope, .count]'
    local foreign
    foreign="$(jq '[.[] | select(.principalType == "ForeignGroup") | .count] | add // 0' "${extract}" 2>/dev/null || echo 0)"
    if [ "${foreign}" -gt 0 ]; then
        emit ""
        emit "**${foreign} assignment(s) belong to principals of another tenant**, such as a partner that supplies the subscription. Their names are in \`../subscription/raw/role-assignments.json\`, not here."
    fi
}

function emit_failed_calls() {
    local -r region_dir="${1}"
    emit_section "Calls that failed"
    emit "Each is a limit that was not read, never evidence of no shortfall."
    emit ""
    local rows=""
    local err call
    while IFS= read -r err; do
        [ -z "${err}" ] && continue
        call="$(basename "${err}" .json.err)"
        rows+="$(basename "$(dirname "$(dirname "${err}")")")"$'\t'"${call}"$'\t'"$(describe_failure "${err}")"$'\n'
    done < <(find "${AZQ_SUB_DIR}/raw" "${region_dir}/raw" -name '*.err' -type f 2>/dev/null | sort)
    if [ -z "${rows}" ]; then
        emit "_(none: every call returned)_"
        return 0
    fi
    jq --raw-input --slurp 'split("\n") | map(select(length > 0) | split("\t"))' <<<"${rows}" |
        render_table "Read for|Call|Cause" >>"${AZSD_REPORT_FILE}"
}

function render_region() {
    local -r region="${1}"
    local -r region_dir="${AZSD_OUTPUT_DIR}/${region}"
    AZSD_MODULE="${region}"
    AZSD_RAW_DIR="${region_dir}/raw"
    AZSD_REPORT_FILE="${region_dir}/limits.md"

    emit_header "${region}"
    emit_offer
    emit_providers "${region}"
    emit_web
    emit_usage_section "Virtual machine cores" "Microsoft.Compute" "${AZSD_RAW_DIR}/vm-usage.json"
    emit_sizes "${region_dir}"
    emit_usage_section "Network" "Microsoft.Network" "${AZSD_RAW_DIR}/network-usage.json"
    emit_usage_section "Storage" "Microsoft.Storage" "${AZSD_RAW_DIR}/storage-usage.json"
    emit_usage_section "SQL" "Microsoft.Sql" "${AZSD_RAW_DIR}/sql-usages.json"
    emit_usage_section "Container Instances" "Microsoft.ContainerInstance" "${AZSD_RAW_DIR}/aci-usages.json"
    emit_activity
    emit_roles
    emit_failed_calls "${region_dir}"
    log_info "wrote ${AZSD_REPORT_FILE}"
}

function count_failed_calls() {
    find "${AZSD_OUTPUT_DIR}" -path "${AZSD_OUTPUT_DIR}/history" -prune -o -name '*.err' -type f -print 2>/dev/null | wc -l | tr -d ' '
}

function main() {
    parse_arguments "${@}"
    validate_arguments
    check_dependencies || exit 1

    # shellcheck source=lib/00-core.bash
    source "${AZSD_LIB_DIR}/00-core.bash" || exit 1

    resolve_subscription || exit 1
    resolve_output_dir || exit 1
    resolve_provenance

    trap 'shutdown SIGINT' SIGINT
    trap 'shutdown SIGTERM' SIGTERM

    log_info "subscription ${AZSD_SUBSCRIPTION_ID}"
    log_info "output ${AZSD_OUTPUT_DIR}"

    read_subscription_wide

    local regions=()
    IFS=',' read -r -a regions <<<"${AZQ_REGIONS}"
    local region
    for region in "${regions[@]}"; do
        read_region "${region}"
        render_region "${region}"
        AZQ_REGIONS_DONE=$((AZQ_REGIONS_DONE + 1))
    done

    # shellcheck disable=SC2034  # read by log() in lib/00-core.bash
    AZSD_MODULE=""
    local failed
    failed="$(count_failed_calls)"
    if [ "${failed}" -gt 0 ]; then
        log_warn "${failed} call(s) failed across ${AZQ_REGIONS_DONE} region(s); each report lists its own under 'Calls that failed'"
        exit "${AZQ_EXIT_PARTIAL}"
    fi
    log_info "read ${AZQ_REGIONS_DONE} region(s); every call returned"
}

if [[ "${BASH_SOURCE[0]:-${0}}" == "${0}" ]]; then
    main "${@}"
fi
