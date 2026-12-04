#!/usr/bin/env bats
# az-quota-read.bash against canned responses. The fake in quota-bin/ replaces
# az on PATH, so the real reading, extract and report code run end to end
# without touching Azure. The fixtures keep the response shapes of each
# endpoint; every id and name in them is invented.

bats_require_minimum_version 1.5.0

readonly SUB="00000000-0000-0000-0000-000000000001"

function setup() {
    export FAKE_AZ_DIR="${BATS_TEST_TMPDIR}/az"
    mkdir -p "${FAKE_AZ_DIR}"
    export PATH="${BATS_TEST_DIRNAME}/quota-bin:${PATH}"
    export AZSD_LOG_LEVEL="error"
    OUT="${BATS_TEST_TMPDIR}/out"
    LIMITS="${OUT}/eastus2/limits.md"

    fixture subscription '{"id":"/subscriptions/x","displayName":"Fixture Subscription","state":"Enabled","subscriptionPolicies":{"quotaId":"CSP_2015-05-01","spendingLimit":"Off"}}'
    fixture providers '[
        {"namespace":"Microsoft.Web","registrationState":"Registered","resourceTypes":[]},
        {"namespace":"Microsoft.Compute","registrationState":"Registered","resourceTypes":[]},
        {"namespace":"Microsoft.Network","registrationState":"Registered","resourceTypes":[]},
        {"namespace":"Microsoft.Storage","registrationState":"Registered","resourceTypes":[]},
        {"namespace":"Microsoft.Sql","registrationState":"Registered","resourceTypes":[]},
        {"namespace":"Microsoft.ContainerInstance","registrationState":"NotRegistered","resourceTypes":[]},
        {"namespace":"Microsoft.Quota","registrationState":"NotRegistered","resourceTypes":[]},
        {"namespace":"Microsoft.Fabric","registrationState":"NotRegistered","resourceTypes":[
            {"resourceType":"capacities","locations":["East US 2","Central US"]},
            {"resourceType":"operations","locations":[]}]},
        {"namespace":"Microsoft.Batch","registrationState":"NotRegistered","resourceTypes":[
            {"resourceType":"batchAccounts","locations":["Central US"]}]}
    ]'
    fixture role-assignments '[
        {"roleDefinitionName":"Owner","principalType":"Group","principalName":"Fixture Team","scope":"/subscriptions/x"},
        {"roleDefinitionName":"Owner","principalType":"ForeignGroup","principalName":"Foreign Principal for Partner Co","scope":"/subscriptions/x"},
        {"roleDefinitionName":"Owner","principalType":"ForeignGroup","principalName":"Foreign Principal for Other Partner","scope":"/subscriptions/x"},
        {"roleDefinitionName":"Reader","principalType":"User","principalName":"jane.doe@example.com","scope":"/subscriptions/x"}
    ]'
    fixture activity '[
        {"eventTimestamp":"2026-01-02T14:37:00Z","operationName":{"value":"Microsoft.Quota/quotas/write"},"status":{"value":"Failed"},"subStatus":{"value":"Unauthorized"},"caller":"jane.doe@example.com","resourceId":"/subscriptions/x/providers/Microsoft.Web/locations/eastus2/providers/Microsoft.Quota/quotas/P1v3","properties":{"statusMessage":"Request failed for jane.doe@example.com."}},
        {"eventTimestamp":"2026-01-02T15:00:00Z","operationName":{"value":"Microsoft.Fabric/register/action"},"status":{"value":"Succeeded"},"caller":"22222222-2222-2222-2222-222222222222","resourceId":"/subscriptions/x/providers/Microsoft.Fabric"},
        {"eventTimestamp":"2026-01-02T16:00:00Z","operationName":{"value":"Microsoft.Storage/storageAccounts/listKeys/action"},"status":{"value":"Succeeded"},"caller":"john.roe@example.com","resourceId":"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/st"}
    ]'
    fixture web-usages '{"value":[
        {"currentValue":0,"limit":30,"name":{"localizedValue":"P1v3","value":"P1v3"},"unit":"Count"},
        {"currentValue":0,"limit":0,"name":{"localizedValue":"Total Regional VMs","value":"*"},"unit":"Count"}]}'
    fixture vm-usage '[{"currentValue":"0","limit":"50","localName":"Total Regional vCPUs","name":{"localizedValue":"Total Regional vCPUs","value":"cores"}}]'
    fixture vm-skus '[
        {"name":"Standard_B2ms","family":"standardBSFamily","locationInfo":[{"location":"eastus2","zones":["1","2","3"]}],"restrictions":[{"type":"Location","reasonCode":"NotAvailableForSubscription","restrictionInfo":{"locations":["eastus2"]}}]},
        {"name":"Standard_D2s_v5","family":"standardDSv5Family","locationInfo":[{"location":"eastus2","zones":["1","2","3"]}],"restrictions":[{"type":"Zone","reasonCode":"NotAvailableForSubscription","restrictionInfo":{"locations":["eastus2"],"zones":["1","3"]}}]},
        {"name":"Standard_D4s_v5","family":"standardDSv5Family","locationInfo":[{"location":"eastus2","zones":["1","2","3"]}],"restrictions":[]}
    ]'
    fixture network-usage '[{"currentValue":1,"limit":100,"name":{"localizedValue":"Public IP Addresses - Standard","value":"StandardSkuPublicIpAddresses"},"unit":"Count"}]'
    fixture storage-usage '{"currentValue":4,"limit":250,"name":{"localizedValue":"Storage Accounts","value":"StorageAccounts"},"unit":"Count"}'
    fixture sql-usages '{"value":[{"name":"VCoreQuota","properties":{"displayName":"Managed instance cores","currentValue":8.0,"limit":32.0,"unit":"VCores"}}]}'
    fixture aci-usages '{"value":[{"currentValue":0,"limit":0,"name":{"localizedValue":"Standard Cores","value":"StandardCores"},"unit":"Count"}]}'
}

function fixture() {
    printf '%s' "${2}" >"${FAKE_AZ_DIR}/${1}.json"
}

function quota_read() {
    "${BATS_TEST_DIRNAME}/../az-quota-read.bash" --subscription "${SUB}" --output-dir "${OUT}" "${@}"
}

function section() {
    sed --quiet "/^## ${1}\$/,/^## /p" "${LIMITS}"
}

@test "every call read: exit 0, offer type shown, no failed calls" {
    run quota_read --region eastus2
    [ "${status}" -eq 0 ]
    grep --quiet --fixed-strings '| CSP_2015-05-01 | Enabled | Off |' "${LIMITS}"
    grep --quiet --fixed-strings '_(none: every call returned)_' "${LIMITS}"
    grep --quiet --fixed-strings '| Managed instance cores | VCoreQuota | 8 | 32 |' "${LIMITS}"
    grep --quiet --fixed-strings '| Storage Accounts | StorageAccounts | 4 | 250 |' "${LIMITS}"
    grep --quiet --fixed-strings '| Total Regional vCPUs | cores | 0 | 50 |' "${LIMITS}"
}

@test "App Service: the regional total is the first row and is called out beside the size rows" {
    run quota_read --region eastus2
    local rows
    rows="$(section 'App Service' | grep '^| ' | sed --quiet '3,4p')"
    [ "$(head --lines=1 <<<"${rows}")" = '| Total Regional VMs | * | 0 | 0 |' ]
    [ "$(tail --lines=1 <<<"${rows}")" = '| P1v3 | P1v3 | 0 | 30 |' ]
    section 'App Service' | grep --quiet --fixed-strings '**Total Regional VMs (`*`): used 0 of limit 0.**'
}

@test "a reading under an unregistered provider is marked, a registered one is not" {
    run quota_read --region eastus2
    section 'Container Instances' | grep --quiet --fixed-strings '**Provider `Microsoft.ContainerInstance` is NotRegistered.**'
    run ! grep --quiet --fixed-strings 'Provider `Microsoft.Sql` is' "${LIMITS}"
    grep --quiet --fixed-strings '| Microsoft.Quota | NotRegistered | 0 of 0 | listed for its state only: nothing is read through it |' "${LIMITS}"
    grep --quiet --fixed-strings '| Microsoft.ContainerInstance | NotRegistered | 0 of 0 | read below from an unregistered provider: not the limit it gets once registered |' "${LIMITS}"
}

@test "a failed call: could not read with its cause, a .err kept, exit 2" {
    printf 'ERROR: (BadRequest) The usages request was refused.\n' >"${FAKE_AZ_DIR}/sql-usages.err"
    run quota_read --region eastus2
    [ "${status}" -eq 2 ]
    [ -s "${OUT}/eastus2/raw/sql-usages.json.err" ]
    section 'SQL' | grep --quiet --fixed-strings '_(could not read: error: (BadRequest) The usages request was refused.)_'
    grep --quiet --fixed-strings '| eastus2 | sql-usages | error: (BadRequest) The usages request was refused. |' "${LIMITS}"
    run ! grep --quiet --fixed-strings '_(none: every call returned)_' "${LIMITS}"
}

@test "--sizes: one row per named size with its kind of restriction" {
    run quota_read --region eastus2 --sizes Standard_B2ms,Standard_D2s_v5,standard_d4s_v5,Standard_M999
    [ "${status}" -eq 0 ]
    grep --quiet --fixed-strings '| 3 | 1 | 1 |' "${LIMITS}"
    grep --quiet --fixed-strings '| Standard_B2ms | standardBSFamily | closed to the subscription in the region (NotAvailableForSubscription) |' "${LIMITS}"
    grep --quiet --fixed-strings '| Standard_D2s_v5 | standardDSv5Family | closed in zones 1, 3; open in zones 2 |' "${LIMITS}"
    grep --quiet --fixed-strings '| Standard_D4s_v5 | standardDSv5Family | available; zones 1, 2, 3 |' "${LIMITS}"
    grep --quiet --fixed-strings '| Standard_M999 | - | not offered in this region |' "${LIMITS}"
}

@test "without --sizes: counts only, and the report says how to name sizes" {
    run quota_read --region eastus2
    grep --quiet --fixed-strings '| 3 | 1 | 1 |' "${LIMITS}"
    grep --quiet --fixed-strings 'pass `--sizes`' "${LIMITS}"
    run ! grep --quiet --fixed-strings '| Standard_B2ms |' "${LIMITS}"
}

@test "--providers: registration, regional offer, and not readable until registered" {
    run quota_read --region eastus2 --providers Microsoft.Fabric,Microsoft.Batch,Microsoft.Nope
    [ "${status}" -eq 0 ]
    grep --quiet --fixed-strings '| Microsoft.Fabric | NotRegistered | 1 of 1 | not readable until registered |' "${LIMITS}"
    grep --quiet --fixed-strings '| Microsoft.Batch | NotRegistered | 0 of 1 | not readable until registered |' "${LIMITS}"
    grep --quiet --fixed-strings '| Microsoft.Nope | not in the provider list | - | - |' "${LIMITS}"
}

@test "the report and the extracts name nobody; the raw files still do" {
    run quota_read --region eastus2
    run ! grep --quiet --recursive --extended-regexp '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' \
        "${LIMITS}" "${OUT}/eastus2/extract" "${OUT}/subscription/extract"
    run ! grep --quiet --recursive --fixed-strings 'Partner Co' \
        "${LIMITS}" "${OUT}/eastus2/extract" "${OUT}/subscription/extract"
    grep --quiet --fixed-strings 'jane.doe@example.com' "${OUT}/subscription/raw/activity.json"
    grep --quiet --fixed-strings 'Partner Co' "${OUT}/subscription/raw/role-assignments.json"
    grep --quiet --fixed-strings '| Microsoft.Quota/quotas/write | Failed | user |' "${LIMITS}"
    grep --quiet --fixed-strings '| Microsoft.Fabric/register/action | Succeeded | service principal |' "${LIMITS}"
    run ! grep --quiet --fixed-strings 'listKeys' "${LIMITS}"
    grep --quiet --fixed-strings '**2 assignment(s) belong to principals of another tenant**' "${LIMITS}"
    grep --quiet --fixed-strings '| Owner | ForeignGroup | subscription | 2 |' "${LIMITS}"
    run ! grep --quiet --fixed-strings '| Reader |' "${LIMITS}"
}

@test "two regions: subscription-wide readings fetched once, regional ones per region" {
    run quota_read --region eastus2,centralus
    [ "${status}" -eq 0 ]
    [ -f "${OUT}/eastus2/limits.md" ]
    [ -f "${OUT}/centralus/limits.md" ]
    local log="${FAKE_AZ_DIR}/calls.log"
    [ "$(grep --count '^provider list' "${log}")" -eq 1 ]
    [ "$(grep --count '^monitor activity-log list' "${log}")" -eq 1 ]
    [ "$(grep --count '^role assignment list --scope' "${log}")" -eq 1 ]
    [ "$(grep --count '^vm list-usage' "${log}")" -eq 2 ]
    [ "$(grep --count 'Microsoft.Web/locations/centralus/usages' "${log}")" -eq 1 ]
    grep --quiet --fixed-strings '| CSP_2015-05-01 | Enabled | Off |' "${OUT}/centralus/limits.md"
}

@test "nothing but reads: no az quota, no write verb" {
    run quota_read --region eastus2
    run ! grep --quiet --extended-regexp '^quota |--method (POST|PUT|PATCH|DELETE)| (create|delete|update|register|set|start|stop) ' "${FAKE_AZ_DIR}/calls.log"
    grep --quiet --fixed-strings 'monitor activity-log list --offset 2d --max-events 5000' "${FAKE_AZ_DIR}/calls.log"
}

@test "a second run keeps the first report under history" {
    run quota_read --region eastus2
    run quota_read --region eastus2
    [ "${status}" -eq 0 ]
    [ "$(find "${OUT}/history" -path '*/eastus2/limits.md' -type f | wc --lines)" -eq 1 ]
    [ -f "${LIMITS}" ]
}

@test "usage errors exit 1 before any call" {
    run quota_read
    [ "${status}" -eq 1 ]
    run quota_read --region 'East US 2'
    [ "${status}" -eq 1 ]
    run quota_read --region eastus2 --sizes 'Standard_B2ms;rm'
    [ "${status}" -eq 1 ]
    [ ! -e "${FAKE_AZ_DIR}/calls.log" ]
}
