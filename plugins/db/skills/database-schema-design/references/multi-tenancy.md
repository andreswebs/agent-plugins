# Multi-Tenancy

Applies to both SQL and NoSQL. The four questions are identical; only the
mechanisms differ.

Answer all four. Most tenancy defects are a mismatch between them: a tenant key
that exists but does not lead its indexes, or isolation that is enforced on the
read path and forgotten on the delete path.

---

## 1. Where does the tenant id live, and what lacks it?

List every table or collection and mark whether it carries the tenant
discriminator. **The interesting rows are the ones that do not.**

A table without a tenant key is one of three things, and they need different
answers:

| Kind                | Example                             | Is it a problem?                        |
| ------------------- | ----------------------------------- | --------------------------------------- |
| Genuinely global    | `countries`, `plans`, `feature_flags` | No                                      |
| Tenant-owned, keyed indirectly | `order_items` under `orders`        | Only if the join is many-to-many        |
| Tenant-owned, keyed by accident | A log table nobody scoped           | Yes                                     |

**The trap is the middle row.** Reaching a tenant through a parent is fine when
the parent is unambiguously owned by one tenant. It stops being fine when the
join is many-to-many, because then there is no predicate meaning "this tenant's
rows" and the boundary becomes an application-layer belief rather than a fact
about the data.

**Check the row counts, not the table count.** A model can have a tenant key on
nine tables out of ten and still have the majority of its rows outside the
boundary, because the unkeyed one is the big one.

## 2. Does the tenant key lead every index that needs it?

If queries are tenant-scoped, they carry the tenant id as an equality predicate,
so it belongs in the **leading edge** of the index. See
[Indexing Strategy](indexing-strategy.md).

**Low cardinality is not a reason to demote it.** Thirty tenants over ten million
rows makes the tenant key the least selective column in the database and it still
leads, because every query constrains it. This is the single most common
tenancy-plus-indexing defect, and it is what "most selective column first"
produces when applied literally.

The failure is quiet. With `WHERE tenant_id = ? AND starred = true` and indexes
on each column separately, the planner picks one and filters the rest, so the
work is proportional to the whole tenant or to the whole flag across all
tenants. It never errors; it just does not scale.

Two cases worth checking by hand, because both silently ignore the tenant key:

- **Full-text indexes.** A text index usually cannot be combined with a second
  index in the same query. If it has no tenant prefix, every search matches
  across all tenants and filters afterwards. Both PostgreSQL and MongoDB support
  putting equality columns in a compound text index; use it.
- **Partial and sparse indexes** on a flag or attribute, which tend to be
  declared per-attribute and without the tenant key.

## 3. Is isolation enforced or conventional?

| Mechanism                                    | Where            | Enforced by       |
| -------------------------------------------- | ---------------- | ----------------- |
| Row-level security (PostgreSQL RLS)          | Database         | The database      |
| Separate schema or database per tenant       | Database         | The topology      |
| A tenant predicate in every query            | Application      | Every future call site |
| A query builder that injects the predicate   | Application      | One place, if nothing bypasses it |

**Conventional isolation is not automatically wrong**, and it is what most
applications run on. But it holds exactly as long as every future call site
remembers, so record which it is. If it is conventional, the useful hardening is
to funnel scoped reads through one builder and check that nothing constructs a
raw query around it.

**Where caller-supplied filters reach a query**, spread the tenant predicate
*after* the caller's, so a supplied value is overwritten rather than honoured.
Order matters, and it is a one-line difference between a scope that cannot be
widened and one that can.

## 4. What is tenant-scoped deletion, and does it reach everything?

Deleting a tenant is where question 1 comes back. Anything without a tenant key
cannot be addressed by a tenant-scoped delete, so it is reached indirectly or not
at all.

Check, in this order:

1. **Enumerate** every table referencing the tenant, directly or through a
   parent.
2. **Read** the delete path and list what it actually removes.
3. **Diff** the two. The difference is your orphan set.
4. **Ask whether the path is atomic.** A cascade that is a sequence of statements
   can be interrupted, and if the tenant row is removed first, nothing can find
   the remainder afterwards: the only handle on it is gone.

See the Lifecycle section of either checklist. Deletion and retention are the
same question asked at two scales.

---

## Choosing a tenancy model

For greenfield work, before any of the above:

| Model                         | Isolation | Cost per tenant | Good for                          |
| ----------------------------- | --------- | --------------- | --------------------------------- |
| Shared schema, tenant column  | Weakest   | Lowest          | Many small tenants, one codebase  |
| Schema per tenant             | Middle    | Middle          | Tens to hundreds, per-tenant customisation |
| Database per tenant           | Strongest | Highest         | Few large tenants, compliance or residency requirements |

Shared-schema is the default and the assumption behind questions 1 to 4. The
other two trade operational cost for a boundary the database enforces rather than
the application.

**Migrating between models is expensive**, so the question worth asking early is
not which is cheapest now but whether any tenant will ever need data residency,
a separate backup or restore, or per-tenant point-in-time recovery. Any one of
those pushes you up the table.
