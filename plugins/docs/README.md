# docs

Skills for documents: write technical documentation, map how to navigate a
documentation site, clean up pages captured as Markdown, and convert between
formats with pandoc.

## Skills

| Skill           | What it does                                                                                                     | Claude Code           |
| --------------- | ---------------------------------------------------------------------------------------------------------------- | --------------------- |
| `documentation` | Writes, reviews and restructures technical documentation with the Diátaxis framework                             | `/docs:documentation` |
| `doc-nav`       | Probes a documentation site and writes a navigation guide that later agents can load as a skill                  | `/docs:doc-nav`       |
| `doc-cleaner`   | Strips navigation, banners, ads and comments from a web page captured as Markdown, leaving the article untouched | `/docs:doc-cleaner`   |
| `pandoc`        | Converts documents between Markdown, DOCX, PDF, HTML, LaTeX, EPUB and other formats, including Mermaid diagrams  | `/docs:pandoc`        |

Every skill also loads on its own when a request matches its description.

## Artifacts

`doc-nav` saves its guides under `AGENT_ARTIFACTS_DIR`, in a `doc-nav`
subdirectory. When the variable is unset it defaults to
`.local/data/agentartifacts` under the current working directory.

## Requirements

- `doc-nav`: Bash and `curl`.
- `pandoc`: `pandoc`, plus a PDF engine such as WeasyPrint or LaTeX for PDF
  output, `mmdflux` to render Mermaid diagrams, and `qpdf` and poppler to
  verify PDF output.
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
claude plugin install docs@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
