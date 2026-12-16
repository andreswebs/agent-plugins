# NoSQL Design Checklist

Complete checklist for designing and reviewing **MongoDB and document-store**
schemas. For relational targets use the
[Schema Design Checklist](schema-design-checklist.md); gate 1 in SKILL.md decides
which.

**The section order is the review order, and it is the same spine as the SQL
checklist.** Only the mechanisms differ. Where an item has a relational
counterpart, it is named, so the two can be read side by side.

Mechanisms and worked shapes are in [NoSQL Design](nosql-design.md).

---

## Pre-Design

- [ ] **Requirements Gathered**: Understand entities and relationships
- [ ] **Access Patterns Identified**: In a document store this is the design
      input, not a later optimisation. The document shape follows the queries
- [ ] **SQL vs NoSQL Decision**: Gate 1 settled, including what sits on the
      database. A store-coupled framework settles it regardless of the data model
- [ ] **Scale Estimate**: Expected volume and growth rate
- [ ] **Read/Write Ratio**: Read-heavy favours embedding, write-heavy favours
      referencing

---

## Modelling

Replaces the SQL checklist's Normalization section. Normal forms do not apply;
the equivalent decision is embed versus reference.

- [ ] **Embed vs Reference Decided Per Relationship**: Read together or
      separately, one-to-few or one-to-many, updated rarely or often
- [ ] **Document Size Bounded**: No document approaches the 16 MB limit, and none
      grows without bound
- [ ] **Unbounded Arrays Identified**: An array that grows per event is the
      canonical document-store mistake. Comments, log lines and memberships
      belong in their own collection past a known ceiling
- [ ] **Duplication Has an Owner**: Where a value is copied into another document
      for read speed, name what updates the copies and what happens if it fails
- [ ] **Patterns Considered**: Schema versioning, attribute, computed, extended
      reference. See [NoSQL Design](nosql-design.md)

---

## Document Design

Replaces Table Design.

### Identity

- [ ] **`_id` Strategy Chosen**: Default ObjectId, or a natural key, or an
      application-generated id. ObjectId is time-sortable, which a random UUID
      is not
- [ ] **Identity Constraint Declared**: If a business key must be unique, there
      is a `unique` index on it. **Nothing else enforces it**
- [ ] **Upsert Selectors Are Unique**: Every upsert selector is backed by a unique
      index, or a duplicate silently misdirects the write

### Field Types

- [ ] **No Field Holds More Than One BSON Type**: Measure this rather than
      assuming it. Mixed `string`/`date` on a timestamp is the common case and it
      breaks range queries and sorts
- [ ] **Dates Stored as Dates**: Not as ISO strings
- [ ] **Numeric Types Consistent**: `int` versus `double` versus `Decimal128`;
      use `Decimal128` for money
- [ ] **Optional Versus Absent Versus Null Distinguished**: Three states, and
      queries treat them differently. `$exists: false` and `: null` are not the
      same predicate

### Constraints

The SQL checklist's NOT NULL, UNIQUE and CHECK have exactly one counterpart here,
and it is off by default.

- [ ] **Validator Present or Its Absence Deliberate**: A `$jsonSchema` collection
      validator is the only document-level constraint the database offers
- [ ] **Validator Actually Runs**: Check `validationLevel` and `validationAction`.
      A validator with `validationAction: "warn"` enforces nothing
- [ ] **Application-Level Schema Distinguished From Database-Level**: An ODM
      schema constrains writes through the ODM. It does nothing about anything
      else that reaches the database
- [ ] **Existing Data Would Pass**: Before attaching a validator, count the
      documents that violate it. This is usually a migration, not a config change

---

## Relationships

- [ ] **References Are Conventions, Not Constraints**: There are no foreign keys.
      Every reference holds only because code maintains it
- [ ] **Reference Fields Indexed**: The equivalent of indexing FKs
- [ ] **External Identifiers Distinguished From Internal Ones**: A field holding a
      third-party id is not a reference into your own data, and it may not be
      unique
- [ ] **Delete Path Verified**: For every child of a deletable parent, name the
      **function** that removes it and confirm it covers every collection holding
      a reference. There is no `ON DELETE` to inspect, so this must be read from
      the code
- [ ] **Orphan Detection Exists Or Is Accepted**: Something reconciles dangling
      references, or their existence is a recorded, accepted state

---

## Indexing

- [ ] **`_id` Indexed**: Automatic, verify
- [ ] **Reference Fields Indexed**: All of them
- [ ] **Query Fields Indexed**: Fields in filters
- [ ] **Sort Fields Indexed**: An unindexed sort is a blocking in-memory sort, and
      it fails outright past its memory limit
- [ ] **Compound Index Order Is ESR**: Equality, then Sort, then Range.
      Selectivity is a tiebreaker within the equality group only
- [ ] **Tenant Key Leads**: Whatever its cardinality
- [ ] **Text Index Has an Equality Prefix**: A `$text` query cannot use a second
      index alongside the text index, so an unprefixed one searches every tenant
- [ ] **Sparse and Partial Indexes Checked**: A **sparse compound** index retains
      a document that has **at least one** of its keys, which is rarely what the
      author intended

### Index Limits

- [ ] **Not Over-Indexed**: Every write maintains every index on the collection
- [ ] **No Redundant Prefixes**: No standalone index on the leading edge of an
      existing compound
- [ ] **Index Set Matches What the Code Declares**: Index creation that swallows
      conflicts can silently leave an older index serving in place of the intended
      one, with different options
- [ ] **Working Set Versus Cache**: Indexes plus hot data against the WiredTiger
      cache, which defaults to about half of RAM. Once the working set exceeds it,
      reads go to disk and latency changes character

---

## Lifecycle

- [ ] **Retention Policy**: Per collection, how long does this data live?
- [ ] **TTL Index Where Retention Is Bounded**: `expireAfterSeconds` is the
      mechanism. A policy without one is a policy nothing enforces
- [ ] **Unbounded Growth Identified**: Which collections only ever grow? Event,
      log and interaction collections are the usual answers and are usually the
      largest
- [ ] **Delete Path Covers Every Child**: The diff between collections referencing
      a parent and collections the delete path reaches
- [ ] **Cascade Atomicity**: A multi-collection cascade is not atomic unless it is
      in a transaction. If the parent is removed first and the process dies, the
      remainder has no handle left
- [ ] **Capped Collections Considered**: Where a bounded ring buffer is what is
      actually wanted

---

## Tenancy

Skip if single-tenant. See [Multi-Tenancy](multi-tenancy.md).

- [ ] **Tenant Key Located**: Which collections carry it and which do not, **by
      document count rather than by collection count**
- [ ] **Unkeyed Collections Classified**: Genuinely global, keyed through an
      unambiguous parent, or unscoped by accident
- [ ] **Indirect Tenancy Is Not Many-to-Many**: If the join from a collection to
      its tenant is many-to-many, there is no predicate meaning "this tenant's
      documents" and the boundary is application belief
- [ ] **Tenant Key Leads Its Indexes**: Including text, sparse and partial ones
- [ ] **Isolation Mechanism Named**: A predicate every query carries, or a builder
      that injects it. There is no row-level security to fall back on
- [ ] **Caller-Supplied Filters Cannot Widen Scope**: The tenant predicate is
      applied **after** any caller-supplied query object, not before
- [ ] **Tenant-Scoped Deletion Reaches Unkeyed Collections**: Or it is recorded
      that it does not

---

## Performance

- [ ] **N+1 Avoided**: A `find` in a loop over a result set. `$lookup` or a single
      `$in` replaces it
- [ ] **Projections Used**: Fetch the fields needed, not whole documents
- [ ] **Pagination Is Not `skip`**: Deep `skip` walks everything it skips. Use a
      range on an indexed sort key
- [ ] **Aggregations Have an Early `$match`**: A `$group` without one cannot use
      an index and scans the collection
- [ ] **Denormalised Counters Have a Rebuild Path**: Cached totals drift. Name
      what recomputes them, and check that no writer replaces a subdocument and
      drops sibling keys with it

---

## Migrations

- [ ] **Backward Compatible**: Readers tolerate both shapes during rollout
- [ ] **Schema Versioning Where Shapes Coexist**: A `schemaVersion` field, with
      readers branching on it. The document-store alternative to a blocking
      backfill
- [ ] **Backfill Is Batched and Resumable**: A single unbatched `updateMany` over
      a large collection is a long-running write
- [ ] **Rollback Path Exists**: Including for validator changes
- [ ] **Tested Against Restored Production Data**: A restored archive in a
      throwaway container, not the live database

---

## Security

- [ ] **Least Privilege**: Per-role database users
- [ ] **Separate Accounts**: Read-only versus read-write
- [ ] **Sensitive Data**: Passwords hashed, PII encrypted, and no credentials or
      tokens stored in job or event payloads
- [ ] **No Operator Injection**: A caller-supplied object reaching a query can
      carry operators. Validate its shape, or whitelist keys

---

## Documentation

- [ ] **Document Shapes Recorded**: With presence rates, since optional fields are
      the norm rather than the exception
- [ ] **Schema Documented**: Field meanings, and which are derived
- [ ] **Indexes Documented**: Why each exists and which query shape it serves
- [ ] **Migration History**: Changelog, including schema versions in use
