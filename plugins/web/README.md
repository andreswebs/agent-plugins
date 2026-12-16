# web

Skills for the web: automate a browser with the agent-browser CLI, either one
installed locally or a headless one running in a container.

## Skills

| Skill                        | What it does                                                                                                    | Claude Code                       |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------- | --------------------------------- |
| `agent-browser`              | Navigates sites, fills forms, takes screenshots, extracts data, saves pages as Markdown and tests web apps      | `/web:agent-browser`              |
| `headless-browser-container` | Connects agent-browser to a headless Chrome or Chromium in a Docker container over the Chrome DevTools Protocol | `/web:headless-browser-container` |

Every skill also loads on its own when a request matches its description.

## Requirements

- `agent-browser`: the `agent-browser` CLI and Chrome, Chromium or another
  browser that speaks the Chrome DevTools Protocol.
- `headless-browser-container`: `agent-browser` 0.17.0 or later, `curl`, `jq`,
  and a browser container that exposes port 9222 on a shared Docker network.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install web@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
