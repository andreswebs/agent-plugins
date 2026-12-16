# devops

Skills for DevOps: build infrastructure with Terraform or OpenTofu, automate
hosts with Ansible, run several processes in one container with s6-overlay,
audit a service before running more than one replica, and turn projects into
cookiecutter templates.

## Skills

| Skill                           | What it does                                                                                                            | Claude Code                             |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------- | --------------------------------------- |
| `ansible`                       | Writes, debugs, converts and hardens Ansible playbooks, roles and inventory, with linting, Molecule tests, CI and Vault | `/devops:ansible`                       |
| `s6-overlay-docker`             | Gives a container a proper PID 1, process supervision and ordered start and stop with s6-overlay v3                     | `/devops:s6-overlay-docker`             |
| `app-ha-checklist`              | Audits a service for what breaks at the second replica and reports a scorecard with evidence                            | `/devops:app-ha-checklist`              |
| `cookiecutter-template-creator` | Creates cookiecutter templates from scratch or from an existing project                                                 | `/devops:cookiecutter-template-creator` |
| `terraform`                     | Writes, tests, reviews and secures Terraform and OpenTofu modules, with CI/CD pipelines and security scanning           | `/devops:terraform`                     |

Every skill also loads on its own when a request matches its description.

## Requirements

- `ansible`: Ansible, plus `ansible-lint`, `yamllint` and Molecule for linting
  and tests.
- `s6-overlay-docker`: a container build tool such as `docker`.
- `cookiecutter-template-creator`: `cookiecutter`.
- `terraform`: Terraform or OpenTofu, and `jq`. Terratest needs Go, and security
  scanning needs `trivy` or `checkov`.
- `app-ha-checklist`: no tools beyond the agent's own.

## Compatibility

| Client                      | Reads                                      |
| --------------------------- | ------------------------------------------ |
| Claude Code                 | `.claude-plugin/plugin.json` and `skills/` |
| Agent Plugins 1.0.0 clients | `plugin.json` and `skills/`                |

## Install

In Claude Code:

```sh
claude plugin marketplace add andreswebs/agent-plugins
claude plugin install devops@andreswebs
```

For other clients and for project-wide setup, see the
[marketplace README](https://github.com/andreswebs/agent-plugins#install).

## Authors

**Andre Silva** - [@andreswebs](https://github.com/andreswebs)

## License

This project is licensed under the [MIT License](LICENSE).
