# ansible-lint reference

Reference for `ansible-lint`: configuration file, command-line flags, environment variables, profiles, rule taxonomy, ignore-file format, and a map of the official documentation.

This document only describes; it does not instruct. For instruction-oriented material, follow the links under "Official documentation map" at the end.

---

## 1. Project facts

| Item                | Value                                                                                                      |
| ------------------- | ---------------------------------------------------------------------------------------------------------- |
| Maintainer          | Ansible community (Red Hat / ansible org)                                                                  |
| Source              | <https://github.com/ansible/ansible-lint>                                                                  |
| Canonical docs host | `https://docs.ansible.com/projects/lint/` (the `ansible.readthedocs.io/projects/lint/` URLs redirect here) |
| License             | GPLv3 (runtime), MIT (own code)                                                                            |
| Support window      | Last two major Ansible versions                                                                            |
| Distribution        | PyPI (`ansible-lint`), pre-commit hook, GitHub Action                                                      |
| Cache directory     | `.cache/` in project root (add to `.gitignore`)                                                            |
| Execution context   | From project root only since v25.7.0 — subdirectory execution unsupported                                  |
| Output streams      | stdout = violations; stderr = logging and statistics                                                       |

---

## 2. Configuration file

### 2.1 Lookup order

`ansible-lint` searches the current working directory, then walks up parent directories until it leaves the git repository. The first match wins.

1.  `.ansible-lint`
2.  `.ansible-lint.yml`
3.  `.ansible-lint.yaml`
4.  `.config/ansible-lint.yml`
5.  `.config/ansible-lint.yaml`

Override the search with `-c <path>` or `--config-file <path>`.

### 2.2 Precedence

| Source                                                    | Behavior               |
| --------------------------------------------------------- | ---------------------- |
| CLI scalar flag                                           | Overrides file value   |
| CLI list flag (`skip_list`, `warn_list`, `exclude_paths`) | Appended to file value |
| Config file                                               | Base values            |

### 2.3 Supported options

| Option                            | Purpose                                            | Default                                      | Accepted values                                              |
| --------------------------------- | -------------------------------------------------- | -------------------------------------------- | ------------------------------------------------------------ |
| `profile`                         | Rule profile selection                             | `null`                                       | `min`, `basic`, `moderate`, `safety`, `shared`, `production` |
| `use_default_rules`               | Load the built-in rule set                         | `true`                                       | bool                                                         |
| `rulesdir`                        | Additional directories scanned for custom rules    | unset                                        | list of paths                                                |
| `skip_list`                       | Rules / tags excluded entirely                     | `[]`                                         | list of rule IDs or tags                                     |
| `enable_list`                     | Activates opt-in rules                             | `[]`                                         | list of rule IDs                                             |
| `warn_list`                       | Demotes matching rules to warnings                 | `[experimental, jinja[spacing], fqcn[deep]]` | list of rule IDs / tags                                      |
| `write_list`                      | Whitelist of autofix transforms                    | `all` (implicit)                             | list of rule IDs or `none`                                   |
| `tags`                            | Report only matching tags                          | all                                          | list of tags                                                 |
| `exclude_paths`                   | Skip these paths                                   | `.cache/` (implicit)                         | list of glob paths                                           |
| `sarif_file`                      | Path to SARIF output file                          | unset                                        | file path                                                    |
| `quiet`                           | Suppress output                                    | `false`                                      | bool                                                         |
| `strict`                          | Treat warnings as failures (exit non-zero)         | `false`                                      | bool                                                         |
| `verbosity`                       | Output verbosity                                   | `0`                                          | integer                                                      |
| `offline`                         | Disable requirements install / schema refresh      | `false`                                      | bool                                                         |
| `mock_modules`                    | Mock missing modules during syntax check           | `[]`                                         | list of module FQCNs                                         |
| `mock_roles`                      | Mock missing roles during syntax check             | `[]`                                         | list of role names                                           |
| `loop_var_prefix`                 | Regex enforced by `loop-var-prefix` rule           | `^(__\|{role}_)`                             | regex                                                        |
| `var_naming_pattern`              | Regex enforced by `var-naming` rule                | `^[a-z_][a-z0-9_]*$`                         | regex                                                        |
| `extra_vars`                      | Variables exposed to syntax validation             | `{}`                                         | YAML mapping                                                 |
| `skip_action_validation`          | Skip module action validation                      | `true`                                       | bool                                                         |
| `kinds`                           | Map file globs to ansible-lint "kinds"             | defaults                                     | list of `kind: pattern` pairs                                |
| `only_builtins_allow_collections` | Collections whitelisted under builtins-only mode   | `[]`                                         | list                                                         |
| `only_builtins_allow_modules`     | Modules whitelisted under builtins-only mode       | `[]`                                         | list                                                         |
| `task_name_prefix`                | Custom prefix template for the `name[prefix]` rule | `{stem} \| `                                 | string template                                              |
| `max_block_depth`                 | Maximum allowed nesting                            | unlimited                                    | integer                                                      |
| `supported_ansible_also`          | Extra Ansible versions treated as supported        | `[]`                                         | list of versions                                             |

---

## 3. Command-line interface

### 3.1 Positional

| Argument    | Purpose                                              |
| ----------- | ---------------------------------------------------- |
| `lintables` | One or more files/paths. Omitted ⇒ auto-detect mode. |

### 3.2 Listing flags

| Flag                    | Purpose                            |
| ----------------------- | ---------------------------------- |
| `-L`, `--list-rules`    | Show all loaded rules              |
| `-T`, `--list-tags`     | List tags and the rules they group |
| `-P`, `--list-profiles` | Show all profiles                  |

### 3.3 Rule selection

| Flag                                    | Purpose                                                                |
| --------------------------------------- | ---------------------------------------------------------------------- |
| `-t TAGS`, `--tags TAGS`                | Run only rules matching these IDs or tags                              |
| `-x SKIP_LIST`, `--skip-list SKIP_LIST` | Suppress rules matching these IDs or tags                              |
| `-w WARN_LIST`, `--warn-list WARN_LIST` | Demote matching rules to warnings                                      |
| `--enable-list ENABLE_LIST`             | Activate opt-in rules by tag                                           |
| `-r RULESDIR`, `--rules-dir RULESDIR`   | Add a custom rules directory (replaces built-ins unless `-R` is given) |
| `-R`                                    | Keep built-in rules when using `-r`                                    |

### 3.4 Profiles

| Flag                                                      | Purpose         |
| --------------------------------------------------------- | --------------- |
| `--profile {min,basic,moderate,safety,shared,production}` | Apply a profile |

### 3.5 Project paths

| Flag                            | Purpose                                  |
| ------------------------------- | ---------------------------------------- |
| `--project-dir PROJECT_DIR`     | Treat this directory as the project root |
| `-c FILE`, `--config-file FILE` | Use this configuration file              |
| `-i FILE`, `--ignore-file FILE` | Use this ignore file                     |
| `--yamllint-file FILE`          | Use this yamllint configuration          |
| `--exclude PATH [PATH ...]`     | Exclude paths from linting               |

### 3.6 Output

| Flag                           | Purpose                                                                               |
| ------------------------------ | ------------------------------------------------------------------------------------- |
| `-f FORMAT`, `--format FORMAT` | Output format: `brief`, `full`, `md`, `json`, `codeclimate`, `quiet`, `pep8`, `sarif` |
| `--sarif-file FILE`            | Write SARIF output to file                                                            |
| `--show-relpath`               | Display relative paths                                                                |
| `--nocolor`                    | Disable color (equivalent to `NO_COLOR=1`)                                            |
| `--force-color`                | Force color (equivalent to `FORCE_COLOR=1`)                                           |
| `-q`                           | Decrease verbosity (repeatable: `-qq`)                                                |
| `-v`                           | Increase verbosity (repeatable: `-vv`)                                                |

### 3.7 Fixing

| Flag                 | Purpose                                                                                                                                                                              |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `--fix [WRITE_LIST]` | Apply autofix transforms. Accepts `all`, `none`, or a comma-separated list of rule IDs/tags. `--fix` alone = `--fix=all`. Triggers YAML reformatting. CLI presence overrides config. |
| `--generate-ignore`  | Write `.ansible-lint-ignore` covering every current violation                                                                                                                        |

### 3.8 Behavior

| Flag                         | Purpose                                                 |
| ---------------------------- | ------------------------------------------------------- |
| `-s`, `--strict`             | Exit non-zero on warnings as well as errors             |
| `--offline` / `--no-offline` | Toggle requirements.yml installation and schema refresh |
| `-h`, `--help`               | Help                                                    |
| `--version`                  | Version string                                          |

---

## 4. Environment variables

| Variable                          | Effect                                                      |
| --------------------------------- | ----------------------------------------------------------- |
| `ANSIBLE_LINT_CUSTOM_RULESDIR`    | Additional rule lookup directory                            |
| `ANSIBLE_LINT_IGNORE_FILE`        | Override ignore-file path                                   |
| `ANSIBLE_LINT_WRITE_TMP`          | Write `--fix` output to temp files instead of the originals |
| `ANSIBLE_LINT_SKIP_SCHEMA_UPDATE` | Skip schema refresh                                         |
| `ANSIBLE_LINT_NODEPS`             | Skip dependency install and module-aware checks             |
| `NO_COLOR`                        | Disable color                                               |
| `FORCE_COLOR`                     | Force color                                                 |

---

## 5. Profiles

Profiles are cumulative: each profile adds rules to the previous one. `null` (no `profile` set) runs the default rule selection without profile gating.

| Profile      | Extends    | Intent                                            |
| ------------ | ---------- | ------------------------------------------------- |
| `min`        | —          | Rules required for Ansible to load content at all |
| `basic`      | `min`      | Common coding issues and style                    |
| `moderate`   | `basic`    | Readability and maintainability                   |
| `safety`     | `moderate` | Non-deterministic or security-risky module usage  |
| `shared`     | `safety`   | Galaxy / automation hub packaging requirements    |
| `production` | `shared`   | AAP validated/certified content requirements      |

### 5.1 Rules added per profile

**`min`** `internal-error`, `load-failure`, `parser-error`, `syntax-check`

**`basic`** `command-instead-of-module`, `command-instead-of-shell`, `deprecated-bare-vars`, `deprecated-local-action`, `deprecated-module`, `inline-env-var`, `key-order`, `literal-compare`, `jinja`, `no-free-form`, `no-jinja-when`, `no-tabs`, `partial-become`, `playbook-extension`, `role-name`, `schema`, `name`, `var-naming`, `yaml`

**`moderate`** `name[template]`, `name[imperative]`, `name[casing]`, `spell-var-name`

**`safety`** `avoid-implicit`, `latest`, `package-latest`, `risky-file-permissions`, `risky-octal`, `risky-shell-pipe`

**`shared`** `galaxy`, `ignore-errors`, `layout`, `meta-incorrect`, `meta-no-tags`, `meta-video-links`, `meta-version`, `meta-runtime`, `no-changed-when`, `no-handler`, `no-relative-paths`, `max-block-depth`, `max-tasks`, `unsafe-loop`

**`production`** `avoid-dot-notation`, `sanity`, `fqcn`, `import-task-no-when`, `meta-no-dependencies`, `single-entry-point`, `use-loop`

---

## 6. Rules

`ansible-lint` ships ~54 built-in rules. Rules carry a string ID; some carry sub-IDs in bracket form (e.g. `name[prefix]`, `jinja[spacing]`, `fqcn[deep]`). The authoritative per-rule reference is the rules index page (see §9).

### 6.1 By category

| Category                      | Rule IDs                                                                                                                                                                                                                                                                                                              |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Code quality / best practices | `args`, `avoid-implicit`, `complexity`, `command-instead-of-module`, `command-instead-of-shell`, `fqcn`, `no-free-form`, `only-builtins`                                                                                                                                                                              |
| Deprecation                   | `deprecated-bare-vars`, `deprecated-local-action`, `deprecated-module`                                                                                                                                                                                                                                                |
| Security / safety             | `ignore-errors`, `inline-env-var`, `no-log-password`, `no-prompting`, `partial-become`, `risky-file-permissions`, `risky-octal`, `risky-shell-pipe`, `no-same-owner`                                                                                                                                                  |
| Syntax / validation           | `jinja`, `jinja-template-extension`, `literal-compare`, `no-jinja-when`, `parser-error`, `syntax-check`, `yaml`                                                                                                                                                                                                       |
| Structure / naming            | `key-order`, `loop-var-prefix`, `name`, `role-name`, `var-naming`                                                                                                                                                                                                                                                     |
| Metadata / packaging          | `galaxy`, `galaxy-version-incorrect`, `meta-incorrect`, `meta-no-tags`, `meta-runtime`, `meta-video-links`, `meta-version`, `layout`, `single-entry-point`                                                                                                                                                            |
| File / extension              | `no-tabs`, `playbook-extension`                                                                                                                                                                                                                                                                                       |
| Other                         | `empty-string-compare`, `internal-error`, `latest`, `load-failure`, `no-changed-when`, `no-handler`, `no-relative-paths`, `package-latest`, `run-once`, `sanity`, `schema`, `warning`, `max-block-depth`, `max-tasks`, `unsafe-loop`, `use-loop`, `avoid-dot-notation`, `import-task-no-when`, `meta-no-dependencies` |

### 6.2 Opt-in rules

Opt-in rules are not loaded automatically and must appear in `enable_list` (unless covered by an active profile, which overrides the opt-in flag). Commonly opt-in:

`args`, `empty-string-compare`, `no-log-password`, `no-same-owner`, `name[prefix]`, `galaxy-version-incorrect`

---

## 7. Tag categories

| Tag                | Scope                                             |
| ------------------ | ------------------------------------------------- |
| `command-shell`    | Use of `command` and `shell` modules              |
| `core`             | Linter internals (schema validation, etc.)        |
| `deprecations`     | Features removed from Ansible                     |
| `experimental`     | Newly introduced rules; warn-only by default      |
| `formatting`       | Code style                                        |
| `idempotency`      | Re-run could produce different results            |
| `metadata`         | Galaxy / collection metadata                      |
| `opt-in`           | Rule must be enabled explicitly via `enable_list` |
| `security`         | Security-relevant rules                           |
| `unpredictability` | Behavior with non-deterministic outcomes          |

`opt-in` and `experimental` tags are ignored when a rule is included by an active profile.

---

## 8. Ignore files

### 8.1 Lookup

| Path                                             | Use                 |
| ------------------------------------------------ | ------------------- |
| `.ansible-lint-ignore`                           | Default ignore file |
| `.config/ansible-lint-ignore.txt`                | Alternate location  |
| Path passed to `-i` / `ANSIBLE_LINT_IGNORE_FILE` | Override            |

### 8.2 Line format

```
<filename> <rule-id> [skip] [# comment]
```

| Field       | Meaning                                                                        |
| ----------- | ------------------------------------------------------------------------------ |
| `filename`  | Path relative to project root                                                  |
| `rule-id`   | Rule ID, optionally with sub-ID (e.g. `name[casing]`)                          |
| `skip`      | Optional. Without it, the violation is reported as a warning. With it, silent. |
| `# comment` | Optional trailing comment                                                      |

`--generate-ignore` produces this file from current violations.

---

## 9. Official documentation map

All canonical pages live under `https://docs.ansible.com/projects/lint/`. `ansible.readthedocs.io/projects/lint/` URLs 302 redirect to the same paths.

| Page         | URL                                                    | Contents                                                                             |
| ------------ | ------------------------------------------------------ | ------------------------------------------------------------------------------------ |
| Home         | <https://docs.ansible.com/projects/lint/>              | Landing page, version banner, top-level nav                                          |
| Installing   | <https://docs.ansible.com/projects/lint/installing/>   | Install methods (pip, pipx, container, pre-commit, GitHub Action)                    |
| Usage        | <https://docs.ansible.com/projects/lint/usage/>        | CLI flags, exit codes, output formats, autofix behavior                              |
| Configuring  | <https://docs.ansible.com/projects/lint/configuring/>  | Configuration file lookup, every supported option, precedence                        |
| Profiles     | <https://docs.ansible.com/projects/lint/profiles/>     | Profile hierarchy and rule contents per profile                                      |
| Rules index  | <https://docs.ansible.com/projects/lint/rules/>        | Per-rule pages with descriptions, problematic vs. correct examples, fix availability |
| Latest rules | <https://docs.ansible.com/projects/lint/rules/latest/> | Recently added / changed rules                                                       |
| Custom rules | <https://docs.ansible.com/projects/lint/custom-rules/> | Authoring custom Python rule classes                                                 |
| Autofix      | <https://docs.ansible.com/projects/lint/autofix/>      | `--fix` mechanics and per-rule transform support                                     |
| Philosophy   | <https://docs.ansible.com/projects/lint/philosophy/>   | Project design intent                                                                |
| Contributing | <https://docs.ansible.com/projects/lint/contributing/> | Development workflow                                                                 |

### 9.1 Navigation conventions

- Left sidebar: section index for the current page.
- Top right: version selector. The version is part of the URL path for older releases (`/projects/lint/<version>/...`).
- Each rule page in the rules index follows a fixed layout: _Problematic code_ → _Correct code_ → _Fix availability_ → _Tags_.
- Cross-references from configuration options to rule pages are direct links; rule IDs in the rules index match the IDs used in `skip_list` / `enable_list` / `warn_list`.

### 9.2 Companion sources

| Source            | URL                                                                        | Use                                                          |
| ----------------- | -------------------------------------------------------------------------- | ------------------------------------------------------------ |
| GitHub repository | <https://github.com/ansible/ansible-lint>                                  | Issue tracker, release notes, source of truth for ID strings |
| Releases          | <https://github.com/ansible/ansible-lint/releases>                         | Changelog per version                                        |
| pre-commit hook   | <https://github.com/ansible/ansible-lint/blob/main/.pre-commit-hooks.yaml> | Hook ID and entrypoint                                       |
| GitHub Action     | <https://github.com/ansible/ansible-lint-action>                           | Inputs, outputs, action versioning                           |
