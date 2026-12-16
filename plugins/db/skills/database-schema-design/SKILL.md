---
name: database-schema-design
description: Design a database schema for PostgreSQL or MongoDB, or audit one that already exists. Use when designing or changing a data model, choosing between SQL and a document store, placing a tenant key, planning indexes or migrations, or when asked to review, assess, or audit an existing database; and when the user mentions schema, ERD, CREATE TABLE, or data model.
---

# Database Schema Design

Two things happen here: designing a schema, and auditing one that exists. They
end in different artifacts, a schema and a report, and the gates below decide
which run you are on before anything else.

**What to establish first, whichever branch:**

- Entities and the relationships between them
- Access patterns: how this data is read and written, and in what ratio
- Scale: current volume, growth rate, and what bounds it
- A tenant boundary, if there is one: [Multi-Tenancy](references/multi-tenancy.md)
- Whether a database already exists, which is gate 2

---

## Two gates, before anything else

Resolve both before picking a process or a checklist. They are independent, and each routes to a different document.

### Gate 1: SQL or NoSQL?

| Condition                                        | Answer                                                      |
| ------------------------------------------------ | ----------------------------------------------------------- |
| The developer stated a DBMS                      | Use it                                                      |
| A database already exists                        | Use what exists; a swap is a separate proposal, not a step   |
| The framework's data layer is **store-coupled**  | Use that store                                              |
| Otherwise                                        | **PostgreSQL**                                              |

**Store-coupled** means the framework's reactivity, offline sync, or query layer is built on one specific database: Meteor on MongoDB, Firebase, Realm, Supabase realtime. Replacing the DBMS then means replacing the framework, which is a different project from designing a schema. **"The data model would fit in a SQL schema" is not sufficient reason to move it** — check what sits on the database, not just what is in it.

Gate 1 picks the checklist, and the two are not interchangeable:

| Gate 1 | Checklist                                                             |
| ------ | --------------------------------------------------------------------- |
| SQL    | [Schema Design Checklist](references/schema-design-checklist.md)      |
| NoSQL  | [NoSQL Design Checklist](references/nosql-design-checklist.md)        |

### Gate 2: greenfield or existing?

| Condition                                                       | Process                            |
| --------------------------------------------------------------- | ---------------------------------- |
| Nothing exists yet                                              | [Design process](#design-process)  |
| A database exists and the ask is to assess, review, or audit it | [Audit process](#audit-process)    |
| A database exists and the ask is to change it                   | Design process, then Phase 4       |

Both processes consume whichever checklist gate 1 picked. The checklist sections are the same questions either way; what differs is whether you are **deciding** them or **verifying** them.

---

## Quick Reference

| Task          | Approach                     | Key Consideration                          |
| ------------- | ---------------------------- | ------------------------------------------ |
| New schema    | Normalize to 3NF first       | Domain modeling over UI                    |
| SQL vs NoSQL  | Gate 1, above                | What sits on the DB, not just what is in it |
| Primary keys  | UUIDv7 or BigInt or UUIDv4   | UUIDv7 for time-sorted distributed IDs     |
| Foreign keys  | Always constrain             | Verify the delete path, not just the DDL   |
| Indexes       | FKs + WHERE columns          | **Equality columns lead**, not selectivity |
| Multi-tenancy | Tenant key leads its indexes | Low cardinality is not a reason to demote  |
| Retention     | Decide it at design time     | What deletes this, and what bounds growth  |
| Migrations    | Always reversible            | Backward compatible first                  |

---

## Design process

For gate 2 = greenfield, and for changes to an existing schema via Phase 4.

0. Gather data requirements: this should be a conversation with the developer

1. Phase 1: ANALYSIS
   - Identify entities and relationships
   - Determine access patterns (read vs write heavy)
   - Settle gate 1 if it is still open

2. Phase 2: DESIGN
   - Normalize to 3NF (SQL) or embed/reference (NoSQL)
   - Define primary keys and foreign keys
   - Choose appropriate data types
   - Add constraints (UNIQUE, CHECK, NOT NULL)
   - Place the tenant key if there is one: [Multi-Tenancy](references/multi-tenancy.md)
   - If using SQL: [SQL Design Basics](references/sql-design-basics.md) for the target shape and the anti-patterns, then the [Schema Design Guidelines](references/schema-design-guidelines.md)

3. Phase 3: OPTIMIZE
   - Plan indexing strategy
   - Consider denormalization for read-heavy queries
   - Add timestamps (created_at, updated_at)
   - Decide retention: what deletes this data, and what bounds its growth

4. Phase 4: (Optional) MIGRATE: only needed if a previous database schema already exists
   - Generate migration scripts (up + down)
   - Ensure backward compatibility
   - Plan zero-downtime deployment

5. Generate production-ready schema

---

## Audit process

For gate 2 = existing, when the ask is to assess rather than to change. **The output is a report.** Keep it to what is there and what it costs; a replacement design is a separate deliverable, and where one looks warranted, say so in a line and let the reader ask for it.

1. **Locate prior measurements before measuring anything yourself.** Look for an existing index audit, slow-query log, schema census, migration post-mortem, capacity review, or incident write-up. If one exists, read it, cite it, and **scope this review to what it deferred or could not see.** A fresh pass over ground somebody already covered carefully is usually worse than theirs, and the questions they explicitly parked are where the unfound problems are.

2. **Inventory what is actually there**, not what the schema files declare. Tables or collections, row counts, sizes, index counts. In a store where the schema is advisory or absent, the declarations and the data disagree, and the data wins.

3. **Walk the checklist gate 1 picked**, section by section. The section order is the review order.

4. **Read the delete paths.** This is the one step that cannot be done from a schema dump, and it is where orphans, unbounded growth, and partial cascades live. See the Lifecycle section of either checklist.

5. **Give every finding its provenance**, and every count its denominator.

   **Provenance** is one of three:

   | Provenance     | Meaning                                                               |
   | -------------- | --------------------------------------------------------------------- |
   | **measured**   | You ran something. Name the instrument and the date                    |
   | **sampled**    | Measured over a window or a subset. Name the window and what it misses |
   | **structural** | Inferred from the schema or the code, with nothing run                 |

   An unlabelled finding reads as measured whether it is or not, which is how a review gets acted on further than its evidence supports.

   **The denominator** is the population the count is over, stated next to the number rather than in a caveats section nobody reaches. "Fourteen tables lack it" invites the wrong conclusion when those tables hold 3% of the rows. Every technique has a denominator it cannot see past: a seven-day usage window cannot see a monthly job, a census of eight fields says nothing about the ninth, and a grep counts matches rather than declarations.

6. **Rank by cost of leaving it alone**, not by effort to fix. Then say plainly what you did not assess, and name the cheapest measurements that would settle the findings still marked **structural**.

---

## Commands

| Command                      | When to Use           | Action                                          |
| ---------------------------- | --------------------- | ----------------------------------------------- |
| `design schema for {domain}` | Starting fresh        | Design process, full schema generation          |
| `normalize {table}`          | Fixing existing table | Apply normalization rules                       |
| `add indexes for {table}`    | Performance issues    | Generate index strategy                         |
| `migration for {change}`     | Schema evolution      | Create reversible migration                     |
| `review schema`              | Code review, audit    | [Audit process](#audit-process), report only    |

**Workflow:** Start with `design schema` → iterate with `normalize` → optimize with `add indexes` → evolve with `migration`

`review schema` is not a step in that workflow. It is the other entry point, and it ends in a report rather than in DDL.

---

## Core Principles

| Principle                   | WHY                         | Implementation                         |
| --------------------------- | --------------------------- | -------------------------------------- |
| Model the Domain            | UI changes, domain doesn't  | Entity names reflect business concepts |
| Data Integrity First        | Corruption is costly to fix | Constraints at database level          |
| Optimize for Access Pattern | Can't optimize for both     | OLTP: normalized, OLAP: denormalized   |
| Plan for Scale              | Retrofitting is painful     | Index strategy + partitioning plan     |

---

## Deep Dive References

Checklists are picked by gate 1, above. These are the topic references:

- [SQL Design Basics](references/sql-design-basics.md) — Target shape, key terms, anti-patterns
- [Normalization (SQL)](references/normalization.md) — Normal forms, when to denormalize
- [Data Types](references/data-types.md) — String, numeric, date/time, boolean types for PostgreSQL
- [Indexing Strategy](references/indexing-strategy.md) — When, what, and how to index
- [Constraints](references/constraints.md) — Primary keys, foreign keys, unique, check
- [UUIDs and Primary Key Types](references/uuids.md) — UUIDv7, UUIDv4, BigInt, ULID comparison and usage
- [Relationship Patterns](references/relationship-patterns.md) — One-to-many, many-to-many, self-referencing, polymorphic
- [Multi-Tenancy](references/multi-tenancy.md) — Tenant key placement, isolation, tenant-scoped deletion. Applies to both DBMSs
- [NoSQL Design (MongoDB)](references/nosql-design.md) — Document patterns, index order, validators, growth
- [Migrations](references/migrations.md) — Zero-downtime patterns, migration template
- [Performance Optimization](references/performance-optimization.md) — Query analysis, N+1, optimization techniques

---

## Extension Points

1. **Database-Specific Patterns:** Add MySQL vs PostgreSQL vs SQLite variations
2. **Advanced Patterns:** Time-series, event sourcing, CQRS
3. **ORM Integration:** TypeORM, Prisma, SQLAlchemy patterns
4. **Monitoring:** Query performance tracking, slow query alerts
