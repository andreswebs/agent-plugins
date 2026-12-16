# Database Schema Design Guidelines

## Table Design

### Table Names

- Use the plural form of the noun representing the resource
- Do not use `data` — while technically plural, it is ambiguous
- Do not use words with identical singular and plural forms

### Primary Key

The primary key column must be named `id`. Some conventions prefix the table name in singular form (e.g. `user_id`), but here we standardize on `id` for all tables.

The primary key format must be either UUIDv7, UUIDv4, or BigInt, and the choice must be consistent across the entire project.

- **UUIDv7** (preferred): use on PostgreSQL 18+ when time-sorted, distributed-safe IDs are needed. UUIDv7 embeds a timestamp and is lexicographically sortable by creation time. See [UUIDs and Primary Key Types](uuids.md) for details.
- **BigInt**: use for single-database systems or pre-PG18 when UUID is not needed.
- **UUIDv4**: use for distributed systems on pre-PG18 when time-sorting is not required.
- **ULID**: an alternative for non-PostgreSQL databases that need time-sorted IDs.

When using numeric IDs, use `BigInt` (64-bit) rather than `Int` (32-bit) to minimize the risk of overflow in the future.

### Column Naming Conventions

Column names must use snake_case, e.g. `user_id`, `access_token`.

Column names should be self-descriptive — it should be possible to roughly infer what data is stored just by reading the name. Use commonly understood terms, and always use the same name for columns with the same meaning across the project. Prioritize clarity above all else.

### Date/Time Columns

Date/time columns must use a past-tense verb followed by the `_at` suffix, e.g. `created_at`, `registered_at`.

The data type must be `BigInt`, storing values as Unix timestamps. The rationale is that Unix timestamps are easy to parse, unaffected by time zones, and natively supported by time-handling libraries in most programming languages. While RDBMS systems provide dedicated DateTime types, their time zone handling varies and depends on database or OS configuration, which can reduce portability.

However, for pure date data unrelated to time zones, use the `Date` type. Carefully consider whether date-only data will truly remain sufficient in the future. For example, even if you initially only need a "registration date," you may eventually need the time as well, so using a Unix timestamp may be preferable.

### Text Columns

Use TEXT instead of VARCHAR for text columns. In PostgreSQL, the only difference between the two types is that VARCHAR enforces a length check; otherwise they are identical.

#### created_at and updated_at

Every table must include a `created_at` column for the record creation timestamp and an `updated_at` column for the last update timestamp. These must be set automatically on creation and update respectively.

For these two columns, use the `TIMESTAMP` type instead of Unix timestamps, despite them representing date/time values.

The reason is that some frameworks handle these columns automatically, and using `TIMESTAMP` aligns with their conventions.

These two columns must be used solely for logging and troubleshooting. They must never be used in the service or system's business logic to make decisions.

For example, do not use `created_at` on the `users` table to determine the user's registration date. If the user's registration date is needed, create a separate `registered_at` column (BigInt type) instead.

This is because `created_at` and `updated_at` may be modified at unintended times, such as during data migrations.

### Boolean/Flag Columns

Flag columns must use prefixes such as `is_` or `has_` to clearly indicate that they are boolean values. Choose the appropriate prefix (`is_`, `has_`, or another) based on the semantic meaning of the flag.

### Magic Numbers

Never use magic numbers as column values.

For example, suppose an `orders` table has a `status` column representing the order state. Designing this column as an Int where 1 means "order completed" and 2 means "delivery processed" is strictly prohibited.

The reason is that without knowing what each number represents, the data cannot be understood, violating the principle that "the table's meaning should be roughly understandable just by looking at it."

Instead, define the `status` column as a text type and store string values such as `ordered` or `delivered`.

### NULL Constraints

By default, design columns to disallow NULL. Only permit NULL when it carries explicit meaning — specifically, when a NULL value explicitly indicates that the data does not exist for that column.

- Allow NULL in relationship columns when the relationship does not exist
- Allow NULL in "next update date" columns when the next update date has not been determined

When allowing NULL, document the reason in a comment.

### Default Values

Set default values when there is a clearly appropriate initial value based on business requirements.

However, do not set a default value when the initial value is unknown and setting it explicitly at record creation is a business requirement. For example, in a healthcare system with a table recording patient body temperature, setting a default value could result in incorrect data being recorded.

### Soft Delete vs. Hard Delete

As a rule, use soft deletion for data that requires business traceability, but keep its use to a minimum.

For soft deletion, add a `deleted_at` column that stores the deletion timestamp; a NULL value indicates the record has not been deleted. If the framework in use follows a different convention, conform to that structure instead.

## Relations

When expressing relationships between tables, use foreign keys. The foreign key column name is formed by concatenating the singular form of the referenced table name with the column name. For example, when referencing the `id` column of the `users` table from another table, name the column `user_id`.

For many-to-many relationships, define a join table. The table name is formed by concatenating the singular form of one table with the plural form of the other. For example, for `users` and `roles`, the join table would be `user_roles`, containing `user_id` and `role_id`. Choose which table name to make singular based on which entity is considered more important in the relationship.

## Indexes

- Create indexes on columns frequently used in search conditions
- Always create indexes on foreign key columns

### Composite Indexes

- Place the column with the highest cardinality (greatest variety of values), or the column most effective at narrowing search results, first
- Design based on commonly used combinations of search conditions
- Consider optimizing for both WHERE and ORDER BY clauses

## Security

- Passwords must always be stored hashed — plaintext storage is strictly prohibited
- For credit card information, use a payment gateway and never store card data internally
