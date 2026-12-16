# Data Types (PostgreSQL)

## String Types

| Type       | Use Case                            | Example                |
| ---------- | ----------------------------------- | ---------------------- |
| CHAR(n)    | Fixed length                        | State codes, ISO codes |
| VARCHAR(n) | Variable length with length check   | Country codes          |
| TEXT       | Variable length (preferred default) | Names, emails, content |

In PostgreSQL, TEXT and VARCHAR are identical in performance. VARCHAR only adds a length check. Prefer TEXT unless a length constraint is a business rule.

```sql
-- PostgreSQL: prefer TEXT, use VARCHAR/CHAR only when length is a business rule
email TEXT NOT NULL,
phone TEXT,
country_code CHAR(2)
```

## Numeric Types

| Type             | Range             | Use Case        |
| ---------------- | ----------------- | --------------- |
| SMALLINT         | -32K to 32K       | Quantities, age |
| INTEGER          | -2.1B to 2.1B     | Counts          |
| BIGINT           | Very large        | IDs, timestamps |
| DECIMAL(p,s)     | Exact precision   | Money           |
| REAL             | 6 decimal digits  | Scientific data |
| DOUBLE PRECISION | 15 decimal digits | Scientific data |

```sql
-- ALWAYS use DECIMAL for money
price DECIMAL(10, 2)  -- $99,999,999.99

-- NEVER use REAL/DOUBLE PRECISION for money
price REAL  -- Rounding errors!
```

## Date/Time Types

```sql
DATE           -- 2025-10-31
TIME           -- 14:30:00
TIMESTAMP      -- 2025-10-31 14:30:00 (no timezone)
TIMESTAMPTZ    -- 2025-10-31 14:30:00+00 (with timezone, preferred)

-- Always store in UTC; use TIMESTAMPTZ
created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
```

Note: PostgreSQL does not have `DATETIME` or `ON UPDATE CURRENT_TIMESTAMP`. Use a trigger or framework-level callback to update `updated_at`.

```sql
-- Trigger to auto-update updated_at
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER set_updated_at
  BEFORE UPDATE ON your_table
  FOR EACH ROW
  EXECUTE FUNCTION update_updated_at();
```

## Boolean

```sql
-- PostgreSQL has native BOOLEAN
is_active BOOLEAN NOT NULL DEFAULT TRUE
```
