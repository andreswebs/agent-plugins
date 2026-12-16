# dev

Skills for software development: write code with discipline, search and rewrite
it by structure, design architecture and interfaces, develop test-first, change
legacy code safely, write OpenAPI specs, and plan QA.

## Skills

| Skill                           | What it does                                                                                                                                     | Claude Code                          |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------ |
| `llm-coding`                    | Guidelines that reduce common LLM coding mistakes: avoid overcomplication, make surgical changes, surface assumptions, define verifiable success | `/dev:llm-coding`                    |
| `ast-grep`                      | Reads code in stages with ast-grep: an outline before opening a file, structural search, and structural rewrites                                 | `/dev:ast-grep`                      |
| `improve-codebase-architecture` | Finds refactors that turn shallow modules into deep ones and reports them with diagrams                                                          | `/dev:improve-codebase-architecture` |
| `interface-design`              | Generates several radically different interface designs for a module with parallel sub-agents, then compares them                                | `/dev:interface-design`              |
| `tdd`                           | Test-driven development with a red-green-refactor loop                                                                                           | `/dev:tdd`                           |
| `legacy-code`                   | Techniques to test, change and refactor code whose tests are missing or untrusted                                                                | `/dev:legacy-code`                   |
| `openapi-specs`                 | Conventions for OpenAPI specs, including polymorphism, enums, file uploads and server-sent events                                                | `/dev:openapi-specs`                 |
| `qa-test-plan`                  | Writes test plans, manual test cases, regression suites, bug reports and Figma design validation checklists                                      | `/dev:qa-test-plan`                  |

Every skill also loads on its own when a request matches its description.

## Artifacts

`improve-codebase-architecture` saves its reports under `AGENT_ARTIFACTS_DIR`,
in a subdirectory named after the skill. When the variable is unset it defaults
to `.local/data/agentartifacts` under the current working directory.

## Requirements

- `ast-grep`: the `ast-grep` CLI.
- `qa-test-plan`: `envsubst`, from GNU gettext, for its scripts. Validating a UI
  against Figma needs a configured Figma MCP server.
- `interface-design`: an agent that can run sub-agents.
- `improve-codebase-architecture`: uses sub-agents when available and explores
  the code directly otherwise.
- The other skills need no tools beyond the agent's own.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install dev@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
