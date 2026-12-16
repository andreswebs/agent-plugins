# db

Skills for databases: design a schema for PostgreSQL or MongoDB, audit one that
already exists, and convert between DBML and SQL.

## Skills

| Skill                    | What it does                                                                                                              | Claude Code                  |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------- | ---------------------------- |
| `database-schema-design` | Designs a PostgreSQL or MongoDB schema, or audits an existing one, with guidance on indexes, migrations and multi-tenancy | `/db:database-schema-design` |
| `dbml`                   | Writes schemas in DBML and converts between DBML and SQL for PostgreSQL, MySQL, MSSQL, Oracle and Snowflake               | `/db:dbml`                   |

Every skill also loads on its own when a request matches its description.

## Requirements

- `dbml`: `dbml2sql` and `sql2dbml`, from the `@dbml/cli` npm package.
- `database-schema-design`: no tools beyond the agent's own.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install db@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
