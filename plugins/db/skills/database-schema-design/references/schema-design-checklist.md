# Database Schema Design Checklist

Complete checklist for designing and reviewing **SQL** schemas. For MongoDB and
other document stores use the [NoSQL Design Checklist](nosql-design-checklist.md);
gate 1 in SKILL.md decides which.

**The section order is the review order. The items under each are SQL-specific.**
Both checklists share the spine, so a reviewer moving between them keeps the same
outline and swaps only the mechanisms.

---

## Pre-Design

- [ ] **Requirements Gathered**: Understand data entities and relationships
- [ ] **Access Patterns Identified**: Know how data will be queried
- [ ] **SQL vs NoSQL Decision**: Gate 1 settled, including what sits on the database
- [ ] **Scale Estimate**: Expected data volume and growth rate
- [ ] **Read/Write Ratio**: Understand if read-heavy or write-heavy

---

## Normalization (SQL)

- [ ] **1NF**: Atomic values, no repeating groups
- [ ] **2NF**: No partial dependencies on composite keys
- [ ] **3NF**: No transitive dependencies
- [ ] **Denormalization Justified**: If denormalized, reason documented

---

## Table Design

### Primary Keys

- [ ] **Primary Key Defined**: Every table has primary key
- [ ] **Key Type Chosen**: UUIDv7, BigInt, or UUIDv4 (see [UUIDs and Primary Key Types](uuids.md))
- [ ] **Meaningful Keys Avoided**: Not using email/username as PK

### Data Types

- [ ] **Appropriate Types**: Correct data types for each column
- [ ] **String Sizes**: VARCHAR sized appropriately
- [ ] **Numeric Precision**: DECIMAL for money, INT for counts
- [ ] **Dates in UTC**: TIMESTAMP for datetime columns

### Constraints

- [ ] **NOT NULL**: Required columns marked NOT NULL
- [ ] **Unique Constraints**: Unique columns (email, username)
- [ ] **Check Constraints**: Validation rules (price >= 0)
- [ ] **Default Values**: Sensible defaults where appropriate

---

## Relationships

### Foreign Keys

- [ ] **Foreign Keys Defined**: All relationships have FK constraints
- [ ] **ON DELETE Strategy**: CASCADE, RESTRICT, SET NULL chosen
- [ ] **ON UPDATE Strategy**: Usually CASCADE
- [ ] **Delete Path Verified**: For every child of a deletable parent, name the
      mechanism (FK `ON DELETE`, trigger, or application code) and confirm it
      covers **every** referencing table. Where it is application code, check it
      is transactional. A declared constraint is evidence; an assumed one is not
- [ ] **Indexes on Foreign Keys**: All FKs are indexed

### Relationship Types

- [ ] **One-to-Many**: Modeled correctly
- [ ] **Many-to-Many**: Junction table created
- [ ] **Self-Referencing**: Parent-child relationships handled
- [ ] **Polymorphic**: Strategy chosen (separate FKs or type+id)

---

## Indexing

### Index Strategy

- [ ] **Primary Key Indexed**: Automatic, verify
- [ ] **Foreign Keys Indexed**: All FKs have indexes
- [ ] **WHERE Columns**: Columns in WHERE clauses indexed
- [ ] **ORDER BY Columns**: Sort columns indexed
- [ ] **Composite Indexes**: Multi-column queries optimized
- [ ] **Column Order**: Equality columns first, then the sort column, then the
      range predicate. Selectivity is a tiebreaker within the equality group only
- [ ] **Tenant Key Leads**: Where queries are tenant-scoped, the tenant column is
      in the leading edge, whatever its cardinality

### Index Limits

- [ ] **Not Over-Indexed**: Only necessary indexes
- [ ] **No Redundant Prefixes**: No standalone index on the leading edge of an
      existing compound
- [ ] **Index Maintenance**: Aware of write impact

---

## Lifecycle

The questions a schema review usually skips. Growth cannot be assessed without
them: an arrival rate is only half of a size.

- [ ] **Retention Policy**: Per table, how long does this data live, and who
      decided? "Forever" is a valid answer once, and a defect when it is the
      default nobody chose
- [ ] **Deletion Mechanism**: Where retention is bounded, the mechanism exists:
      a partition drop, a scheduled job, a TTL. A policy with no mechanism is a
      policy nothing enforces
- [ ] **Unbounded Growth Identified**: Which tables only ever grow? Logs, audit
      trails, events and outboxes are the usual answers, and they are usually the
      largest tables in the database by the time anybody looks
- [ ] **Delete Path Covers Every Child**: The diff between tables referencing a
      parent and tables the delete path actually reaches. That difference is the
      orphan set
- [ ] **Cascade Atomicity**: If the cascade is application code, is it in one
      transaction? A cascade interrupted after the parent row is gone leaves
      children nothing can find

---

## Tenancy

Skip if single-tenant. Otherwise all four, and see
[Multi-Tenancy](multi-tenancy.md) for how to answer them.

- [ ] **Tenant Key Located**: Which tables carry it, and which do not, **by row
      count rather than by table count**
- [ ] **Unkeyed Tables Classified**: Each one is genuinely global, keyed through
      an unambiguous parent, or unscoped by accident
- [ ] **Tenant Key Leads Its Indexes**: Including full-text and partial indexes,
      which are the two that silently ignore it
- [ ] **Isolation Mechanism Named**: RLS, schema-per-tenant, or a predicate every
      query carries. If conventional, is it funnelled through one builder?
- [ ] **Tenant-Scoped Deletion Reaches Unkeyed Tables**: Or it is recorded that
      it does not

---

## Performance

- [ ] **Joins Optimized**: N+1 queries avoided
- [ ] **SELECT \* Avoided**: Only fetch needed columns
- [ ] **Pagination**: LIMIT/OFFSET or cursor-based
- [ ] **Aggregations**: Pre-calculated for expensive queries

---

## Migrations

- [ ] **Backward Compatible**: New columns nullable initially
- [ ] **Up and Down**: Rollback scripts provided
- [ ] **Data Migrations Separate**: Schema vs data separated
- [ ] **Tested on Staging**: Migrations tested

---

## Security

- [ ] **Least Privilege**: Minimal database permissions
- [ ] **Separate Accounts**: Read-only vs read-write
- [ ] **Sensitive Data**: Passwords hashed, PII encrypted
- [ ] **Parameterized Queries**: SQL injection prevented

---

## Documentation

- [ ] **ERD Created**: Entity-relationship diagram
- [ ] **Schema Documented**: Column descriptions
- [ ] **Indexes Documented**: Why each index exists
- [ ] **Migration History**: Changelog of changes
