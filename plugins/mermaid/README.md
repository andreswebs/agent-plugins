# mermaid

Skills for writing diagrams as code with Mermaid, from flowcharts and sequence
diagrams to C4 architecture.

## Skills

| Skill                     | What it does                                                                                               | Claude Code                        |
| ------------------------- | ---------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| `mermaid-diagrams`        | Writes class, sequence, flowchart, entity relationship, state, git, gantt, chart and architecture diagrams | `/mermaid:mermaid-diagrams`        |
| `mermaid-c4-architecture` | Documents a software architecture with C4 diagrams: context, container, component, deployment and dynamic  | `/mermaid:mermaid-c4-architecture` |

Every skill also loads on its own when a request matches its description.

## Requirements

No tools beyond the agent's own. Exporting a diagram to SVG or PNG needs
`mmdc`, from `@mermaid-js/mermaid-cli`.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install mermaid@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
