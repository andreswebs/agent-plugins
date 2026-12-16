# Constraints

## Primary Keys

```sql
-- Auto-generated identity (PostgreSQL, preferred)
id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY

-- UUIDv7 (PostgreSQL 18+, time-sorted, distributed systems)
id UUID PRIMARY KEY DEFAULT uuidv7()

-- UUIDv4 (distributed systems, pre-PG18)
id UUID PRIMARY KEY DEFAULT gen_random_uuid()

-- Composite (junction tables)
PRIMARY KEY (student_id, course_id)
```

## Foreign Keys

```sql
FOREIGN KEY (customer_id) REFERENCES customers(id)
  ON DELETE CASCADE     -- Delete children with parent
  ON DELETE RESTRICT    -- Prevent deletion if referenced
  ON DELETE SET NULL    -- Set to NULL when parent deleted
  ON UPDATE CASCADE     -- Update children when parent changes
```

| Strategy | Use When                                 |
| -------- | ---------------------------------------- |
| CASCADE  | Dependent data (order_items)             |
| RESTRICT | Important references (prevent accidents) |
| SET NULL | Optional relationships                   |

## Other Constraints

```sql
-- Unique
email TEXT UNIQUE NOT NULL

-- Composite unique
UNIQUE (student_id, course_id)

-- Check
price DECIMAL(10,2) CHECK (price >= 0)
discount INT CHECK (discount BETWEEN 0 AND 100)

-- Not null
name TEXT NOT NULL
```
