# pwsh

Skills for PowerShell: writing, reviewing and verifying PowerShell scripts and modules.

## Skills

| Skill  | What it does                                                                                                                                                                               | Claude Code  |
| ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------ |
| `pwsh` | Conventions for PowerShell scripts, functions and modules, with a verify script that parses and lints each file with PSScriptAnalyzer, including compatibility with Windows PowerShell 5.1 | `/pwsh:pwsh` |

Every skill also loads on its own when a request matches its description.

## Requirements

- PowerShell 7.4 or later, as `pwsh`.
- The PSScriptAnalyzer module, for the verify script. Without it the script
  only parses the files and reports them as unverified.
- Pester 6, for the guidance on tests.

```sh
pwsh -NoProfile -Command 'Install-PSResource -Name PSScriptAnalyzer, Pester -Scope CurrentUser -TrustRepository'
```

The skill was last verified against PowerShell 7.6.6, PSScriptAnalyzer 1.25.0
and Pester 6.2.0, on macOS. Its guidance for Windows PowerShell 5.1 was checked
with PSScriptAnalyzer's compatibility rules, not by running on Windows.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install pwsh@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
