# cli-dev

Skills for developing command-line tools: designing their interface and
evaluating how well they serve people and AI agents.

## Skills

| Skill                | What it does                                                                                                          | Claude Code                   |
| -------------------- | --------------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| `cli-design`         | UX principles, visual techniques and practical patterns for building, improving and reviewing command-line interfaces | `/cli-dev:cli-design`         |
| `agent-dx-cli-scale` | Scores how well a CLI is designed for AI agents                                                                       | `/cli-dev:agent-dx-cli-scale` |

Every skill also loads on its own when a request matches its description.

## Requirements

No tools beyond the agent's own.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install cli-dev@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
