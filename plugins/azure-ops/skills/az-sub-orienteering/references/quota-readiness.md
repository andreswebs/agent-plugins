# Quota readiness

Before a design is built in a subscription: compare what it needs against the
subscription's quotas, size restrictions and provider registrations in the
target region, and write one request that covers every blocker in advance.

`limits.md` below is the report `scripts/az-quota-read.bash` writes per region.
Everything the agent writes lands beside it.

## Steps

1. **Settle scope with the person.** Confirm each default, ask the two that
   have none:

   | Decision     | Default                                                                                   | Why                                                                                                           |
   | ------------ | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
   | Environments | Every environment the design places in the subscription                                   | Limits are per subscription and region, so a smaller environment meets the same wall                          |
   | Headroom     | The design's need plus headroom, each number justified in one line                        | A second request costs a round trip, most of all through a partner (offer type `CSP_*` in the Offer section) |
   | Error text   | If a deployment already failed, its exact error text, obtained before reading anything    | The error states the enforced limit; a quota page states the displayed one                                    |
   | Regions      | Ask                                                                                       |                                                                                                               |
   | Audience     | Ask who files the request and who reads it                                                |                                                                                                               |

   Done when all five are answered.

2. **Read the limits**, and meanwhile list the needs. The three pieces of work
   are independent, so the needs list (step 3) and any research (step 4) can go
   to parallel readers while the script runs.

   ```sh
   scripts/az-quota-read.bash --subscription "${SUBSCRIPTION_ID}" --region "${REGION}" \
       --sizes "${VM_SIZES}" --providers "${EXTRA_PROVIDERS}"
   ```

   `--sizes` takes every virtual machine size the design names; `--providers`
   every namespace it needs beyond the ones under "Resource providers" in the
   report. Both come from step 3, so run again once they are known: a run costs
   about a minute. Done when `limits.md` exists for each region and every row
   of its "Calls that failed" table is carried into step 5 as not readable.

3. **List what the design needs**, one table:

   | Environment | Service | Exact size | Count on day one | Named scale-ups | Built or designed | Needed by | Source |
   | ----------- | ------- | ---------- | ---------------- | --------------- | ----------------- | --------- | ------ |

   Done when every cell holds a value or "not stated in the record".

4. **Find how each service outside the table below is read and raised.** For
   each: the call that reads its limit, the way an increase is requested, and
   the Microsoft page that says so. Done when each has a source and a quote, or
   "not found".

5. **Write `comparison.md`**: one row per need against the limit read for it,
   each marked `CONFIRMED` (read from the subscription, or stated by a
   deployment error) or `INFERRED`, by the rules under
   [Reading the limits](#reading-the-limits). Done when every row of the needs
   table has a row here, and every limit that was not read says "not readable"
   with its cause.

6. **Write `request.md`** in the structure under
   [The request](#the-request). Done when every shortfall in `comparison.md`
   appears in exactly one of its sections and every number cites its row.

7. **Close.** Search what will be kept in a shared record for addresses:

   ```sh
   grep --recursive --line-number --extended-regexp '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "${KEPT_DIR}"
   ```

   Done when it prints nothing. `raw/` is never kept: the activity log and the
   role list name people, and the size list is megabytes. `extract/` and
   `limits.md` are written to be kept as they are.

## Reading the limits

- **A displayed limit is not an enforced one.** Only a successful creation
  proves a limit usable; a deployment error states the limit that was applied.
  Where the two disagree, the error is `CONFIRMED` and the displayed row is
  not.
- **App Service: read `Total Regional VMs` beside every size row.** Both
  limits apply and the lower one decides, so sizes showing 30 are unusable
  under a regional row of 0. The usages endpoint answers differently across
  subscriptions and regions (the regional row tracking one size in one place,
  a single row in another), so treat any App Service row as `INFERRED` until a
  plan has been created.
- **A limit read from an unregistered provider is not the limit.** The report
  marks these. Container Instances has read 0 cores unregistered and 10 after
  registration.
- **A refused read is "not readable", never "no shortfall".** Most providers
  refuse their usages until registered, while the provider list still answers
  with the regions each resource type is offered in.
- **A published default is not this subscription's limit.** Defaults are
  stated per offer type; a partner-supplied subscription has read 32 SQL
  Managed Instance cores against a published 1,440.
- **A size restriction is not processor quota.** It appears only in the size
  list, per size, as closed in the region or closed in some zones. Check every
  size the design names by name.
- **A limit can differ by region within one subscription.** Read every region
  the design could fall back to before recommending one.
- **Compare before calling a reading a restriction.** A limit of 0, hundreds
  of closed sizes, or a limit far below the published default: run the script
  against an older subscription in the same tenant and state both numbers.
- **The activity log changes whom the request goes to.** A self-service quota
  request that already failed `Unauthorized` means the people on the
  subscription cannot raise it themselves. A fetched count far below what the
  subscription is known to have done means the log under-returned.
- **Name what cannot be read.** A limit with no call that exposes it goes in
  the request's last section, not out of the document.

## The request

`request.md`, addressed to whoever files it, short enough to forward. Numbers
cite `comparison.md`; the table of need against limit stays there.

1. **What is asked**, one paragraph. If a deployment failed, quote its error
   in full and say that the displayed and the enforced limit differ: a request
   for more than the displayed limit misses the problem.
2. **Quota to raise.** Service, region, limit today, limit requested, one line
   on how the number is made up. The requested limit is the total wanted, not
   the increase.
3. **Size restrictions to lift.** Each named size and whether it is closed in
   the region or in which zones.
4. **Checked and sufficient.** Used, limit and need, so nobody asks again.
5. **Not part of this request.** Provider registrations, and which kind of
   principal can make them, from "Who can register a provider".
6. **Could not be read.** Each limit and why.

The three kinds in sections 2, 3 and 5 are raised by different routes, which
is why they are kept apart. State who may file a request only as far as a
source says: quote it, or write "not found".

## Proving a limit by creating something

The script creates nothing, and neither does the agent. When a row that
matters stays `INFERRED` or not readable, propose a probe: the smallest
resource of that kind, in a resource group made for it, deleted afterwards,
written as a script the person reviews and runs. One such probe settled an
Azure-SSIS runtime's limit that no call exposes.

## How each limit is read and raised

Checked against Microsoft's documentation in December 2026. "Quotas" is the
Quotas page of the Azure portal.

| Limit | Read by | Raised by | Microsoft page |
| ----- | ------- | --------- | -------------- |
| App Service plan instances, per size and region | The `Microsoft.Web` usages endpoint. Microsoft documents only the portal reading | Quotas, App Service: one request per size and region. Never request `Total Regional VMs`; it follows the sizes. Where it shows 0 of 0 with no size rows, deploy first and file a support request quoting the whole error. Zone-redundant and Isolated plans go by support request | [Troubleshoot non-zone-redundant quota requests for Azure App Service](https://learn.microsoft.com/en-us/troubleshoot/azure/app-service/troubleshoot-non-zone-redundant-quota-requests) |
| Virtual machine cores, per family and regional total | `az vm list-usage` | Quotas, Compute, per family; needs Contributor. An approved family increase raises the regional total with it. A refused request offers a support request | [Increase VM-family vCPU quotas](https://learn.microsoft.com/en-us/azure/quotas/per-vm-quota-requests), [Increase regional vCPU quotas](https://learn.microsoft.com/en-us/azure/quotas/regional-quota-requests) |
| Virtual machine sizes closed to the subscription | `az vm list-skus --all` | Support request: issue type "Service and subscription limits (quotas)", quota type "Compute-VM (core-vCPUs) subscription limit increases". List every size in one request. A procedure for lifting a zone restriction alone: not found | [SKU not available errors](https://learn.microsoft.com/en-us/azure/azure-resource-manager/troubleshooting/error-sku-not-available), [Azure region access request process](https://learn.microsoft.com/en-us/troubleshoot/azure/general/region-access-request-process) |
| Network: public addresses, virtual networks | `az network list-usages` | Support request opened from Quotas, Microsoft.Network; quota type "Networking"; needs Contributor | [Increase networking quotas](https://learn.microsoft.com/en-us/azure/quotas/networking-quota-requests) |
| Storage accounts per region | `az storage account show-usage` | Quotas, Storage: self-service from 250 up to 1,000; needs Contributor | [Increase Azure Storage account quotas](https://learn.microsoft.com/en-us/azure/quotas/storage-account-quota-requests) |
| SQL Managed Instance cores, per hardware series | The `Microsoft.Sql` usages endpoint. One General Purpose core counts 1 unit, one Business Critical core 4. A limit of 0 means no default is set for the offer in that region | Support request: "Service and subscription limits (quotas)", problem type "SQL Database Managed Instance". Subnet quotas no longer apply | [Resource limits, Azure SQL Managed Instance](https://learn.microsoft.com/en-us/azure/azure-sql/managed-instance/resource-limits), [Request a quota increase](https://learn.microsoft.com/en-us/azure/azure-sql/database/quota-increase-request) |
| Container Instances standard cores | The `Microsoft.ContainerInstance` usages endpoint, after registration. Published default 100 | Support request, issue type "Quota" | [Resource availability and quota limits for Azure Container Instances](https://learn.microsoft.com/en-us/azure/container-instances/container-instances-resource-and-quota-limits) |

Outside the script's fixed set, as far as they have been met:

| Limit | Read by | Raised by | Microsoft page |
| ----- | ------- | --------- | -------------- |
| Fabric capacity units, per region | `Microsoft.Fabric/locations/<region>/usages` (api-version 2023-11-01), only once the provider is registered | Quotas, Microsoft Fabric, "New Quota Request"; on refusal a support request with quota type "Microsoft Fabric" | [Microsoft Fabric quotas](https://learn.microsoft.com/en-us/fabric/enterprise/fabric-quotas) |
| Azure-SSIS integration runtime cores | Not readable: no call or portal page is documented. Published limit 64 per subscription | Support request; quota type not found | [Azure subscription and service limits](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/azure-subscription-service-limits) |
| Managed DevOps Pools | Not readable: its usages endpoint has answered `InvalidResourceType` | Not found | |

The script reads each provider's own endpoint and never `az quota`: the quota
service needs `Microsoft.Quota` registered, and has answered `BadRequest` for
SQL, an empty list for Container Instances and `ServiceUnavailable` for Fabric.

**The SQL usage names are changing.** The script lists every usage of the
region. Microsoft is retiring the single `VCoreQuota` name in favour of one
name per hardware series, so expect rows named for the series.

**No baseline exists.** Microsoft publishes no checklist of quotas to request
for a new production subscription. Say "not found"; a baseline assembled from
published defaults would be invention. The nearest guidance is to raise quota
requests when the subscription is provisioned.

## Who files

For a subscription supplied by a Cloud Solution Provider partner, Microsoft's
Partner Center documentation says "CSP customers can't create support requests
themselves. They must contact you for support", and that only the direct-bill
partner or indirect provider that supplies the subscription opens requests in
the Azure portal on the customer's behalf
([Provide different types of support to your customers](https://learn.microsoft.com/en-us/partner-center/customers/customer-support),
[Which support portal should I use?](https://learn.microsoft.com/en-us/partner-center/support/support-resource-options)).
Whether the self-service Quotas page works for a customer's own users on such
a subscription: not found. One such request has been seen to fail
`Unauthorized`.

The role list shows who the partner is: principals of another tenant holding
Owner. `limits.md` counts them; their names are in the raw role list. Name the
partner in the request deliberately, from there.
