# agent-plugins

A Claude Code plugin marketplace whose plugins are also
[Agent Plugins](https://agent-plugins.org) 1.0.0 packages. Each plugin lives in
its own directory under `plugins/` and works in Claude Code and in any client
that implements the Agent Plugins format.

## Plugins

| Plugin                              | Description                                                                                                                                                                    |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [azure-ops](plugins/azure-ops/)     | Skills and MCP servers for operating Azure subscriptions and Azure DevOps organisations                                                                                        |
| [meta-skills](plugins/meta-skills/) | Skills for building, field-testing and recording agent skills, keeping a wiki of what is learned about them, and handing tasks over as reviewable runbooks                     |
| [py](plugins/py/)                   | Skills for Python tooling: uv projects and scripts, ruff linting and formatting, ty and strict pyright type checking                                                           |
| [shell](plugins/shell/)             | Skills for the command line: defensive Bash scripting, portable POSIX sh verified on dash and busybox ash, jq for JSON, shelltestrunner tests, calculations with bc, and hunting down misplaced files |
| [pwsh](plugins/pwsh/)               | Skills for PowerShell: writing, reviewing and verifying PowerShell scripts and modules |
| [agentic](plugins/agentic/)         | Skills for working with agent harnesses: introspect the harness an agent runs in, and restructure agent instruction files such as AGENTS.md and CLAUDE.md                      |
| [inter](plugins/inter/)             | Skills for working through ideas with the user: brainstorm, stress-test a plan by questioning, break texts, plans and questions down into graphs of atomic thoughts, and hand a conversation off to another agent |
| [aws-ops](plugins/aws-ops/)         | Skills and MCP servers for operating AWS accounts with the AWS CLI: compute, data, networking, security, observability and cost                                                |
| [sdd](plugins/sdd/)                 | Skills for spec-driven development: write EARS requirements, derive a traced technical design, fact-check a plan against the code, and split it into dependency-mapped tickets |
| [scholarly-research](plugins/scholarly-research/) | Skills for reproducible literature work: resolve references, search scholarly databases, snowball citations, harvest collections over OAI-PMH, fetch legal open-access full texts and file records into Zotero, with every query logged, plus arXiv papers as complete Markdown, fundamentals study guides for a paper or topic, and cleanup of scanned Chinese and Japanese books for OCR |
| [brazil-public-data](plugins/brazil-public-data/) | Skills for Brazilian public data: municipal statistics from IBGE and municipal official gazettes from Querido Diário, with every request logged |
| [dev](plugins/dev/)                 | Skills for software development: coding discipline, structural code search, architecture and interface design, test-driven development, legacy code, OpenAPI specs and QA test plans |
| [devops](plugins/devops/)           | Skills for DevOps: Terraform and OpenTofu modules, Ansible automation, multi-process containers with s6-overlay, audits for running more than one replica, and cookiecutter project templates |
| [mermaid](plugins/mermaid/)         | Skills for Mermaid: writing diagrams as code, from flowcharts and sequence diagrams to C4 architecture                                                                         |
| [cli-dev](plugins/cli-dev/)         | Skills for developing command-line tools: designing their interface and evaluating how well they serve people and AI agents                                                    |
| [db](plugins/db/)                   | Skills for databases: designing and auditing PostgreSQL and MongoDB schemas, and converting between DBML and SQL                                                               |
| [docs](plugins/docs/)               | Skills for documents: writing technical documentation, navigating documentation sites, cleaning up captured pages, and converting between formats with pandoc                  |
| [web](plugins/web/)                 | Skills for the web: browser automation with agent-browser, on a local browser or a headless one in a container                                                                 |
| [pdf](plugins/pdf/)                 | Skills for PDF files: merging, splitting, rotating, encrypting, optimizing and inspecting them with qpdf                                                                       |

## Install

### Claude Code

Add the marketplace, then install a plugin by name:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install azure-ops@andreswebs
```

The same commands work inside a session as `/plugin marketplace add` and
`/plugin install`.

To offer the marketplace to everyone working in a project, add it to the
project's `.claude/settings.json`. Claude Code prompts each person to install
it once they trust the folder:

```json
{
  "extraKnownMarketplaces": {
    "andreswebs": {
      "source": { "source": "github", "repo": "andreswebs/agent-plugins" }
    }
  },
  "enabledPlugins": {
    "azure-ops@andreswebs": true
  }
}
```

### Other Agent Plugins clients

Each `plugins/<name>/` directory is a self-contained Agent Plugins 1.0.0
package. The format does not define how packages are installed, so load one
the way your client loads a package from a local directory or a git
subdirectory; see its documentation.

## Layout

```text
.claude-plugin/marketplace.json   Claude Code catalog; lists every plugin
plugins/<name>/
  plugin.json                     Agent Plugins manifest
  mcp.json                        MCP servers, read by both formats
  skills/<skill>/SKILL.md         Agent Skills, read by both formats
  .claude-plugin/plugin.json      Claude Code manifest
  README.md
  LICENSE
scripts/check-plugins.bash        static checks for the whole repository
```

The repository root is a marketplace, not a package. Each plugin carries two
manifests because the formats read different files: Agent Plugins requires
`plugin.json` at the package root with a closed schema, and Claude Code reads
`.claude-plugin/plugin.json`. Claude Code looks for MCP servers in `.mcp.json`
by default, so the Claude manifest points it at the shared `mcp.json` with
`"mcpServers": "./mcp.json"`. Keep `name` and `version` identical in both.

Claude-only components such as `agents/`, `hooks/` or `commands/` load in
Claude Code and are ignored by other clients, but a plugin that ships them no
longer conforms fully to the Agent Plugins specification. Prefer skills and
MCP servers.

## Add a plugin

1. Create `plugins/<name>/` with a `plugin.json` that validates against the
   [Agent Plugins schema](https://agent-plugins.org/schemas/1.0.0/plugin.schema.json).
2. Add skills under `skills/` and MCP servers in `mcp.json`, as needed.
3. Add `.claude-plugin/plugin.json` with the same `name` and `version`. It is
   required when the plugin has an `mcp.json`, for the redirect above.
4. Add an entry to `.claude-plugin/marketplace.json` with
   `"source": "./plugins/<name>"` and the same `name`. Leave `version` out of
   the entry; the manifests own it.
5. Add a `README.md` and a copy of the repository `LICENSE`. The plugin is
   installed on its own, without the rest of this repository.
6. Run `scripts/check-plugins.bash`.

## Develop

Load a plugin in place for one session, without installing it:

```sh
claude --plugin-dir ./plugins/azure-ops
```

Run `/reload-plugins` inside the session to pick up edits.

`scripts/check-plugins.bash` checks the catalog against the plugin
directories, compares the two manifests of every plugin, compares the copies of
each reference listed in its `SHARED_REFERENCES`, validates the portable files
against the Agent Plugins schemas, and runs `claude plugin validate` when Claude
Code is installed. It needs `jq` and `uv`. The `ci` workflow runs it on every pull request and every push to
`main`.

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
