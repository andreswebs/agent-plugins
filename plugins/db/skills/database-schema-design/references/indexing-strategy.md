# Indexing Strategy

## When to Create Indexes

| Always Index         | Reason              |
| -------------------- | ------------------- |
| Foreign keys         | Speed up JOINs      |
| WHERE clause columns | Speed up filtering  |
| ORDER BY columns     | Speed up sorting    |
| Unique constraints   | Enforced uniqueness |

```sql
-- Foreign key index
CREATE INDEX idx_orders_customer ON orders(customer_id);

-- Query pattern index
CREATE INDEX idx_orders_status_date ON orders(status, created_at);
```

## Index Types (PostgreSQL)

| Type    | Best For           | Example                           |
| ------- | ------------------ | --------------------------------- |
| B-Tree  | Ranges, equality   | `price > 100` (default)           |
| Hash    | Exact matches only | `email = 'x@y.com'`               |
| GIN     | Full-text, JSONB   | `to_tsvector('english', content)` |
| GiST    | Geometric, ranges  | Range types, spatial data         |
| Partial | Subset of rows     | `WHERE is_active = true`          |

```sql
-- Full-text search index (PostgreSQL)
CREATE INDEX idx_articles_search
  ON articles USING GIN (to_tsvector('english', title || ' ' || content));

-- Partial index
CREATE INDEX idx_active_users ON users(email) WHERE is_active = true;
```

## Composite Index Order

A composite index is usable only from its **leading edge**. A query that does not
constrain the first column cannot use the index at all:

```sql
CREATE INDEX idx_customer_status ON orders(customer_id, status);

-- Uses index (customer_id first)
SELECT * FROM orders WHERE customer_id = 123;
SELECT * FROM orders WHERE customer_id = 123 AND status = 'pending';

-- Does NOT use index (status alone)
SELECT * FROM orders WHERE status = 'pending';
```

**Rule, in this order:**

1. **Equality** predicates (`=`, `IN`) first
2. **Sort** column next (`ORDER BY`)
3. **Range** predicate last (`>`, `<`, `BETWEEN`)

Selectivity is a **tiebreaker within step 1 only**, not the ordering principle.

MongoDB calls this **ESR** (Equality, Sort, Range). PostgreSQL has no name for it
and behaves the same way, so the rule is the same on both.

**Why range goes last.** A range predicate ends the usable prefix: columns after
it can still be read from the index, but they can no longer be *seeked*, so an
`ORDER BY` placed after a range becomes a sort rather than an index walk.

**"Most selective column first" is a common rule and it is wrong.** It fails
hardest exactly where indexes matter most:

| Case                | Selectivity-first says       | Correct                                            |
| ------------------- | ---------------------------- | -------------------------------------------------- |
| `tenant_id` = 1 of 30 | Demote it, it is unselective | **Lead with it**: every query constrains it         |
| `status` = 1 of 4   | Demote it                    | Lead with it if queries always filter on it         |
| A range column      | Lead if highly selective     | Always last, whatever its selectivity               |

A low-cardinality column that appears in **every** query belongs in the prefix.
Thirty distinct tenant ids over ten million rows is not a reason to demote the
tenant key; it is the reason the index exists. See
[Multi-Tenancy](multi-tenancy.md).

## Index Redundancy

Because a composite index serves its leading edge, a standalone index on that
prefix is usually redundant:

```text
{tenant_id, created_at}   makes  {tenant_id}  redundant
{a, b, c}                 makes  {a}  and  {a, b}  redundant
{a, b}                    does NOT make  {b}  redundant
```

Redundant indexes cost write amplification and storage, and on a restore they
cost rebuild time. Drop the prefix, keep the compound.

**Two cautions before dropping anything:**

- **A usage counter is negative evidence.** Zero reads over a week can mean the
  index is dead or that the path is seasonal, monthly, or out of cycle. Confirm
  against the query shapes in the code, not only against a counter.
- **A unique index encodes a constraint**, whether or not the current code asked
  for it. Dropping one removes a guarantee the data may satisfy only because the
  index has been enforcing it.

## Index Pitfalls

| Pitfall              | Problem                        | Solution                                |
| -------------------- | ------------------------------ | --------------------------------------- |
| Over-indexing        | Slow writes                    | Only index what's queried               |
| Selectivity ordering | Unused index on scoped queries | Equality first, then sort, then range   |
| Tenant key demoted   | Every scoped query scans       | Tenant key leads                        |
| Redundant prefixes   | Write and rebuild cost         | Drop the prefix, keep the compound      |
| Missing FK indexes   | Slow JOINs                     | Always index FKs                        |
