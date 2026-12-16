# shell

Skills for the command line: write and review defensive Bash scripts and BATS
tests, write portable POSIX sh scripts verified under dash and busybox ash,
query and reshape JSON with jq, test CLI programs with shelltestrunner,
do engineering arithmetic and estimation with bc, and hunt down files you wrote
but cannot locate.

## Skills

| Skill         | What it does                                                                                                                                                   | Claude Code          |
| ------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------- |
| `bash`        | Conventions and defensive patterns for Bash scripts, shell libraries and BATS tests, with a triage gate for which features a script has earned                 | `/shell:bash`        |
| `posix`       | Conventions and defensive patterns for portable POSIX sh scripts, with dash and busybox ash as the baseline and a verify script that runs each file under both | `/shell:posix`       |
| `jq`          | The jq CLI and language for querying, filtering, transforming and building JSON and JSON Lines                                                                 | `/shell:jq`          |
| `shelltest`   | Writes shelltestrunner `.test` files for command-line programs                                                                                                 | `/shell:shelltest`   |
| `math`        | Calculations with bc, Fermi estimation, capacity planning and SRE math such as percentiles, Little's Law and error budgets                                     | `/shell:math`        |
| `find-needle` | Hunts down a file you wrote but cannot locate, from a half-remembered name or topic, and states which places were searched                                     | `/shell:find-needle` |

Every skill also loads on its own when a request matches its description.

## Requirements

- `bash`: `shellcheck` and `shfmt`, plus `bats-core` for tests. Its patterns
  assume GNU coreutils, with documented probes for BSD and macOS.
- `posix`: `shellcheck` and `shfmt`. Running scripts under dash and busybox ash
  needs `docker` or `podman`; without one the skill falls back to lint and
  syntax checks and reports the script as unverified.
- `jq`: `jq`.
- `shelltest`: `shelltestrunner`.
- `math`: `bc`.
- `find-needle`: Bash 4.4 or later, `fd`, `rg` and `jq` 1.7 or later. It keeps a
  record of each hunt under `XDG_STATE_HOME`, or `~/.local/state` when unset.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install shell@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
