# UUIDs and Primary Key Types

## Choosing a Primary Key Type

| Type   | Sortable by Time | Distributed-Safe | PostgreSQL Support         | Use When                                                |
| ------ | ---------------- | ---------------- | -------------------------- | ------------------------------------------------------- |
| UUIDv7 | Yes              | Yes              | Native in PG 18+           | Preferred default for PostgreSQL 18+                    |
| BigInt | Yes (sequential) | No               | All versions               | Single-database systems, or pre-PG18 without UUID needs |
| UUIDv4 | No               | Yes              | All versions (`uuid` type) | Distributed systems on pre-PG18                         |
| ULID   | Yes              | Yes              | No native support          | Non-PostgreSQL databases needing time-sorted IDs        |

### Decision Flow

1. **PostgreSQL 18+?** → Use **UUIDv7**
2. **Pre-PG18, need distributed IDs?** → Use **UUIDv4** (or UUIDv7 with polyfill)
3. **Pre-PG18, single database?** → Use **BigInt**
4. **Not PostgreSQL?** → Consider **ULID** for time-sorted IDs, or use the DBMS's native ID type

---

## UUIDv7 (Preferred for PostgreSQL 18+)

UUIDv7 (RFC 9562) embeds a 48-bit Unix millisecond timestamp in the most
significant bits of a standard UUID, making it lexicographically sortable
by creation time while remaining a fully compliant UUID.

### Comparison

| Property         | UUIDv4 | ULID | UUIDv7   |
| ---------------- | ------ | ---- | -------- |
| Sortable by time | No     | Yes  | Yes      |
| Random bits      | 122    | 80   | 74       |
| String length    | 36     | 26   | 36       |
| Binary size      | 16 B   | 16 B | 16 B     |
| Standard         | RFC    | Spec | RFC 9562 |
| Native PG 18+    | Yes    | No   | Yes      |

### Why UUIDv7 over ULID (in PostgreSQL)

- **IETF standard** (RFC 9562) — not a community spec
- **Native PostgreSQL 18+ support** via `uuidv7()` function
- **No display mismatch** — looks like a normal UUID in database tools
- **Zero friction** with the `uuid` column type — no encoding conversion
- **Wide library support** — available in Go, Python, Java, Node.js, and others

### UUIDv7 Structure

```text
 0                   1                   2                   3
 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1 2 3 4 5 6 7 8 9 0 1
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|                         unix_ts_ms (32 bits)                  |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|          unix_ts_ms (16 bits) |  ver  |  rand_a (12 bits)     |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|var|           rand_b (62 bits)                                |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
|                       rand_b (continued)                      |
+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+-+
```

- **48 bits**: Unix timestamp in milliseconds
- **4 bits**: version (0b0111 = 7)
- **12 bits**: rand_a (sub-millisecond sequencing or random)
- **2 bits**: variant (0b10)
- **62 bits**: rand_b (random)
- Total entropy: 74 bits per millisecond (sufficient for any practical load)

### PostgreSQL Storage

Use the native `uuid` column type. PostgreSQL 18+ provides `uuidv7()`
natively:

```sql
CREATE TABLE example (
    id UUID PRIMARY KEY DEFAULT uuidv7(),
    name TEXT NOT NULL
);
```

For pre-PG18, a polyfill function can be used:

```sql
CREATE OR REPLACE FUNCTION uuidv7() RETURNS uuid AS $$
SELECT encode(
  set_byte(
    set_byte(
      overlay(
        uuid_send(gen_random_uuid())
        placing substring(int8send(floor(extract(epoch FROM clock_timestamp()) * 1000)::bigint) from 3)
        from 1 for 6
      ),
      6, (get_byte(uuid_send(gen_random_uuid()), 6) & 0x0f) | 0x70
    ),
    8, (get_byte(uuid_send(gen_random_uuid()), 8) & 0x3f) | 0x80
  ),
  'hex'
)::uuid;
$$ LANGUAGE SQL VOLATILE;
```

### Generation Strategy

**Prefer application-side generation** for most operations:

- The ID is available before INSERT — useful for related records, logging,
  and returning IDs to clients immediately
- Consistent behavior regardless of PostgreSQL version

**Use `DEFAULT uuidv7()`** on columns as a safety net:

- Catches cases where application code forgets to set an ID
- Useful for manual SQL operations, migrations, seed scripts
- On PG 18+ this is zero-cost (native function)

### Indexing Benefits

B-tree indexes on `uuid` columns preserve UUIDv7 temporal ordering.
PostgreSQL compares uuid values byte-by-byte (MSB first), and UUIDv7 places
the timestamp in the most significant bytes:

- `ORDER BY id` returns rows in approximate chronological order
- Range scans (`WHERE id > $1`) efficiently find "everything after this time"
- Insertions are sequential (append to B-tree right edge), avoiding the page
  splits and fragmentation of random UUIDv4
- Cursor-based pagination works using just the PK:
  `WHERE id > $cursor ORDER BY id LIMIT N`

---

## BigInt

The simplest option for single-database PostgreSQL systems.

```sql
CREATE TABLE example (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL
);
```

- Works on all PostgreSQL versions
- Sequential by nature — sortable by insertion order
- Compact (8 bytes vs 16 bytes for UUID)
- Not suitable for distributed ID generation (gaps, collisions across nodes)
- Use `BIGINT` (64-bit) rather than `INT` (32-bit) to avoid overflow

---

## UUIDv4

Use when distributed uniqueness is needed but UUIDv7 is not available.

```sql
CREATE TABLE example (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL
);
```

- Works on all PostgreSQL versions (via `pgcrypto` extension or PG 13+ built-in)
- Fully random — not sortable by creation time
- 122 bits of randomness — extremely low collision probability
- B-tree index fragmentation due to random insertion order

---

## ULID (Alternative for Non-PostgreSQL Databases)

ULID (Universally Unique Lexicographically Sortable Identifier) is a
community specification providing time-sorted unique IDs. It encodes a
48-bit timestamp and 80 bits of randomness into a 26-character
Crockford Base32 string.

ULIDs are a good choice when:

- The DBMS is not PostgreSQL (e.g. MySQL, MongoDB, DynamoDB)
- Time-sorted IDs are needed but UUIDv7 is not natively supported
- The 26-character string format is preferred over UUIDs

ULIDs are **not recommended for PostgreSQL** because:

- No native `ulid` column type — must be stored as `TEXT` or `BYTEA`,
  or converted to UUID format (losing the display advantage)
- UUIDv7 provides the same time-sorting benefit with native `uuid` type support

---

## Gotchas

- **Clock skew** (UUIDv7, ULID): depend on the system clock. Backward jumps
  produce out-of-order timestamps. On modern cloud infra this is typically
  negligible.
- **Not cryptographically unpredictable** (UUIDv7, ULID): the timestamp is
  extractable. Do not use for security tokens (password resets, API keys).
- **74 bits of randomness** (UUIDv7): less than UUIDv4's 122, but 2^74 values
  per millisecond is more than sufficient for any real workload.
- **Within-millisecond ordering** (UUIDv7): RFC 9562 allows but does not
  mandate monotonic sub-millisecond ordering. Two UUIDv7s generated in the
  same millisecond may not sort in generation order — millisecond precision
  is usually sufficient.
- **ID exposure**: sequential BigInt IDs leak record counts and creation
  order. If this is a concern, use UUIDv7 or UUIDv4 instead.
