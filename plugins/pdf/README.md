# pdf

Skills for PDF files: merge, split, rotate, encrypt, optimize and inspect them
with qpdf.

## Skills

| Skill      | What it does                                                                            | Claude Code     |
| ---------- | --------------------------------------------------------------------------------------- | --------------- |
| `qpdf-cli` | Merges, splits, rotates, encrypts, decrypts, optimizes and inspects PDF files with qpdf | `/pdf:qpdf-cli` |

Every skill also loads on its own when a request matches its description.

## Requirements

- `qpdf-cli`: `qpdf`.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install pdf@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
