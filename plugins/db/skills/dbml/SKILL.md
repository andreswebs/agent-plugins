---
name: dbml
description: Design database schemas using DBML syntax and convert between DBML and SQL for PostgreSQL, MySQL, MSSQL, Oracle, and Snowflake. Use for database schema creation, SQL generation, and schema documentation.
compatibility: Requires @dbml/cli package (dbml2sql and sql2dbml commands)
metadata:
  version: "1.0"
  category: database
allowed-tools: Bash(dbml2sql:*) Bash(sql2dbml:*) Read Write
---

# DBML (Database Markup Language) Skill

This skill helps you work with DBML for database schema design and SQL generation. DBML is a simple, readable DSL for defining database schemas that can be converted to SQL for various database systems.

## Quick Start

### Convert DBML to SQL

```sh
# PostgreSQL
dbml2sql schema.dbml --postgres -o schema.sql

# MySQL
dbml2sql schema.dbml --mysql -o schema.sql

# MSSQL
dbml2sql schema.dbml --mssql -o schema.sql

# Oracle
dbml2sql schema.dbml --oracle -o schema.sql
```

### Convert SQL to DBML

```sh
# From PostgreSQL
sql2dbml dump.sql --postgres -o schema.dbml

# From MySQL
sql2dbml dump.sql --mysql -o schema.dbml

# From MSSQL
sql2dbml dump.sql --mssql -o schema.dbml

# From Snowflake
sql2dbml dump.sql --snowflake -o schema.dbml

# From Oracle
sql2dbml dump.sql --oracle -o schema.dbml
```

## Common Tasks

### 1. Create Database Schema

When creating a new schema:

1. Design tables with appropriate column types
2. Define primary keys and indexes
3. Add foreign key relationships
4. Include documentation notes
5. Generate SQL for target database

Example DBML schema:

```dbml
Table users {
  id integer [primary key]
  username varchar(255) [unique, not null]
  email varchar(255) [unique, not null]
  created_at timestamp [default: `now()`]

  indexes {
    (username, email) [unique]
  }
}

Table posts {
  id integer [primary key]
  title varchar(255) [not null]
  content text
  user_id integer [ref: > users.id]
  created_at timestamp [default: `now()`]
}
```

### 2. Define Relationships

DBML supports all relationship types:

- `>` many-to-one: `posts.user_id > users.id`
- `<` one-to-many: `users.id < posts.user_id`
- `-` one-to-one: `users.id - user_profiles.user_id`
- `<>` many-to-many: `students.id <> courses.id`

Example with relationships:

```dbml
Table orders {
  id integer [primary key]
  user_id integer [ref: > users.id]
  total decimal(10,2) [not null]
  status order_status [not null]
}

Enum order_status {
  pending
  processing
  shipped
  delivered
  cancelled
}
```

### 3. Convert Existing SQL

To convert an existing SQL schema:

1. Export your database schema to SQL file
2. Use sql2dbml with appropriate database flag
3. Review and enhance the generated DBML
4. Add documentation and notes

```sh
# Export from database (example for PostgreSQL)
pg_dump -s mydb > schema.sql

# Convert to DBML
sql2dbml schema.sql --postgres -o schema.dbml
```

### 4. Add Documentation

DBML supports notes at multiple levels:

```dbml
Table users {
  id integer [primary key]
  email varchar [note: 'User email for authentication']

  Note: 'Core user table for authentication system'
}

Project my_app {
  database_type: 'PostgreSQL'
  Note: 'E-commerce platform database'
}
```

## Best Practices

### Naming Conventions

- Use snake_case for tables and columns
- Be consistent with singular vs plural table names
- Prefix foreign keys with referenced table name

### Relationships

- Always define foreign keys explicitly
- Use appropriate relationship types
- Document complex relationships with notes

### Indexes

- Add indexes for foreign keys
- Create composite indexes for common queries
- Use unique indexes for business constraints

### Data Types

- Use appropriate column types for target database
- Consider enums for fixed value sets
- Be consistent with timestamp usage

## Command Reference

### dbml2sql

Converts DBML files to SQL DDL statements.

```sh
dbml2sql [options] <files...>

Options:
  --mysql                    Generate MySQL SQL
  --postgres                 Generate PostgreSQL SQL
  --mssql                    Generate MSSQL SQL
  --oracle                   Generate Oracle SQL
  -o, --out-file <path>      Output to file
```

### sql2dbml

Converts SQL files to DBML format.

```sh
sql2dbml [options] <files...>

Options:
  --mysql                    Parse MySQL SQL
  --postgres                 Parse PostgreSQL SQL
  --mssql                    Parse MSSQL SQL
  --snowflake                Parse Snowflake SQL
  --oracle                   Parse Oracle SQL
  --mysql-legacy             Use legacy MySQL parser
  --postgres-legacy          Use legacy PostgreSQL parser
  --mssql-legacy             Use legacy MSSQL parser
  -o, --out-file <path>      Output to file
```

Note: Legacy parsers are faster but less accurate.

## DBML Syntax Reference

For complete DBML syntax documentation, see [references/dbml.syntax.md](references/dbml.syntax.md).

## Common Patterns

### User Authentication

```dbml
Table users {
  id uuid [primary key, default: `gen_random_uuid()`]
  email varchar(255) [unique, not null]
  password_hash varchar(255) [not null]
  created_at timestamp [default: `now()`]
}

Table sessions {
  id uuid [primary key]
  user_id uuid [ref: > users.id, not null]
  token varchar(255) [unique, not null]
  expires_at timestamp [not null]
}
```

### E-commerce

```dbml
Table products {
  id integer [primary key, increment]
  name varchar(255) [not null]
  price decimal(10,2) [not null]
  stock integer [default: 0]
}

Table order_items {
  order_id integer [ref: > orders.id]
  product_id integer [ref: > products.id]
  quantity integer [not null]
  price decimal(10,2) [not null]

  indexes {
    (order_id, product_id) [primary key]
  }
}
```

## Error Handling

Common issues:

- **Syntax errors**: Check brackets, quotes, semicolons
- **Invalid references**: Ensure tables/columns exist
- **Type mismatches**: Verify column types match for relationships
- **Duplicate definitions**: Check for duplicate names

## Dependencies

Install DBML CLI tools if not present:

```sh
npm install -g @dbml/cli
```

This provides both `dbml2sql` and `sql2dbml` commands.
