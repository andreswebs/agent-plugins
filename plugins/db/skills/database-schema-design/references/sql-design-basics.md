# SQL Design Basics

Reached from the design process when gate 1 answered SQL. Vocabulary, a worked
target, and the mistakes worth naming.

---

## What a finished schema looks like

```sql
CREATE TABLE users (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE orders (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  total DECIMAL(10,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_orders_user ON orders(user_id, created_at DESC);
```

Note the two things the shorter version of this example used to omit, both of
which are checklist items: an explicit `ON DELETE`, and a compound index whose
leading column is the equality predicate rather than a bare `user_id`.

---

## Key Terms

| Term                 | Definition                                                               |
| -------------------- | ------------------------------------------------------------------------ |
| **Normalization**    | Organizing data to reduce redundancy (1NF → 2NF → 3NF)                   |
| **3NF**              | Third Normal Form - no transitive dependencies between columns           |
| **OLTP**             | Online Transaction Processing - write-heavy, needs normalization         |
| **OLAP**             | Online Analytical Processing - read-heavy, benefits from denormalization |
| **Foreign Key (FK)** | Column that references another table's primary key                       |
| **Access Pattern**   | How your app reads/writes data (queries, joins, filters)                 |
| **Denormalization**  | Intentionally duplicating data to speed up reads                         |

---

## Anti-Patterns

| Avoid                           | Why                                            | Instead                                                              |
| ------------------------------- | ---------------------------------------------- | -------------------------------------------------------------------- |
| VARCHAR(255) everywhere         | Hides intent; in PostgreSQL TEXT is equivalent | Use TEXT, or size VARCHAR per field when length validation is needed |
| FLOAT for money                 | Rounding errors                                | DECIMAL(10,2)                                                        |
| Missing FK constraints          | Orphaned data                                  | Always define foreign keys                                           |
| No indexes on FKs               | Slow JOINs                                     | Index every foreign key                                              |
| Storing dates as strings        | Can't compare/sort                             | DATE, TIMESTAMPTZ types                                              |
| `SELECT *` in queries           | Fetches unnecessary data                       | Explicit column lists                                                |
| Non-reversible migrations       | Can't rollback                                 | Always write DOWN migration                                          |
| Adding NOT NULL without default | Breaks existing rows                           | Add nullable, backfill, then constrain                               |
| Ordering an index by selectivity | Unusable for scoped queries                   | Equality columns lead, then sort, then range                         |
| A table nothing ever deletes from | Unbounded growth nobody chose                 | Decide retention, then give it a mechanism                           |
