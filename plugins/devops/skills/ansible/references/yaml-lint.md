# yamllint reference

A linter for YAML files. Checks syntax validity, key duplication, and cosmetic issues (indentation, line length, trailing spaces, quoting, etc.).

## Project facts

| Field          | Value                                      |
| -------------- | ------------------------------------------ |
| Author         | Adrien Vergé                               |
| License        | GPL-3.0                                    |
| Source         | https://github.com/adrienverge/yamllint    |
| Documentation  | https://yamllint.readthedocs.io/en/stable/ |
| Package (PyPI) | `yamllint`                                 |
| Written in     | Python                                     |

## Installation

| Method                     | Command                                                        |
| -------------------------- | -------------------------------------------------------------- |
| pip (user)                 | `pip install --user yamllint`                                  |
| Fedora / CentOS            | `sudo dnf install yamllint`                                    |
| Debian ≥ 8, Ubuntu ≥ 16.04 | `sudo apt-get install yamllint`                                |
| macOS (Homebrew)           | `brew install yamllint`                                        |
| FreeBSD                    | `pkg install py-yamllint`                                      |
| OpenBSD                    | `doas pkg_add py-yamllint`                                     |
| Alpine                     | `apk add yamllint`                                             |
| From source                | `python -m build && pip install --user dist/yamllint-*.tar.gz` |

## Command-line interface

### Synopsis

```
yamllint [OPTIONS] [FILE_OR_DIR ...]
yamllint [OPTIONS] -
```

Positional arguments are files or directories. Directories are walked recursively; only files matching the `yaml-files` patterns in the active configuration are inspected. `-` reads YAML from standard input.

### Options

| Short | Long            | Argument       | Default | Description                                                                     |
| ----- | --------------- | -------------- | ------- | ------------------------------------------------------------------------------- |
| `-h`  | `--help`        |                |         | Show help and exit.                                                             |
| `-v`  | `--version`     |                |         | Show version and exit.                                                          |
| `-c`  | `--config-file` | `PATH`         |         | Path to a custom configuration file.                                            |
| `-d`  | `--config-data` | `YAML_OR_NAME` |         | Inline configuration as a YAML string, or a preset name (`default`, `relaxed`). |
|       | `--list-files`  |                |         | List files that would be linted, then exit.                                     |
| `-f`  | `--format`      | `FORMAT`       | `auto`  | Output format. See **Output formats** below.                                    |
| `-s`  | `--strict`      |                |         | Return a non-zero exit code on warnings as well as errors.                      |
|       | `--no-warnings` |                |         | Output only error-level problems; warnings are suppressed.                      |

### Output formats (`-f`)

| Value      | Description                                                                          |
| ---------- | ------------------------------------------------------------------------------------ |
| `auto`     | Pick `colored` when stdout is a TTY, `github` under GitHub Actions, else `standard`. |
| `standard` | Plain (non-colored) text.                                                            |
| `colored`  | Forced ANSI colors.                                                                  |
| `parsable` | Machine-readable: `file:line:column: [level] message (rule)`.                        |
| `github`   | GitHub Actions workflow-command annotations.                                         |

### Exit codes

| Code | Meaning                                                                |
| ---- | ---------------------------------------------------------------------- |
| `0`  | No problems, or only warnings without `--strict`.                      |
| `1`  | At least one error-level problem was found.                            |
| `2`  | At least one warning-level problem was found and `--strict` was given. |
| `-1` | Configuration or file-access error.                                    |

## Configuration

### Lookup order

yamllint resolves a configuration by consulting, in order, until one is found:

1.  `-c PATH` / `--config-file PATH` on the command line.
2.  `-d ...` / `--config-data ...` on the command line.
3.  `.yamllint`, `.yamllint.yaml`, or `.yamllint.yml` in the current working directory or any parent directory, up to the user's home or filesystem root.
4.  The file named by the `YAMLLINT_CONFIG_FILE` environment variable.
5.  `$XDG_CONFIG_HOME/yamllint/config` or `~/.config/yamllint/config`.
6.  The built-in `default` preset.

### Top-level keys

| Key                | Type                          | Description                                                                                          |
| ------------------ | ----------------------------- | ---------------------------------------------------------------------------------------------------- |
| `extends`          | string                        | Name of a preset (`default`, `relaxed`) or a path to another config to inherit from.                 |
| `rules`            | mapping                       | Map of rule name → rule configuration. See **Rule configuration**.                                   |
| `yaml-files`       | list of glob patterns         | File patterns considered YAML when walking directories. Default: `['*.yaml', '*.yml', '.yamllint']`. |
| `ignore`           | gitignore-style block or list | Paths to skip globally. Mutually exclusive with `ignore-from-file`.                                  |
| `ignore-from-file` | path or list of paths         | Read ignore patterns from external files (e.g. `.gitignore`). Mutually exclusive with `ignore`.      |
| `locale`           | string                        | Locale for `quoted-strings` and related checks, e.g. `en_US.UTF-8`.                                  |

### Rule configuration

A rule entry under `rules:` accepts one of three forms:

| Form                 | Example                                   | Effect                                                                                    |
| -------------------- | ----------------------------------------- | ----------------------------------------------------------------------------------------- |
| Enable with defaults | `trailing-spaces: enable`                 | Rule active with default options.                                                         |
| Disable              | `comments-indentation: disable`           | Rule inactive.                                                                            |
| Options mapping      | `line-length: {max: 120, level: warning}` | Rule active with the given options. `level` may be set to `error` (default) or `warning`. |

Per-rule `ignore` and `ignore-from-file` keys are accepted inside the options mapping and use the same gitignore-style syntax as the top-level keys:

```yaml
rules:
  trailing-spaces:
    ignore: |
      /generated/*.yaml
      !/generated/keep-me.yaml
```

### Ignore patterns

`ignore` accepts `.gitignore`-style patterns:

| Pattern                       | Matches                                          |
| ----------------------------- | ------------------------------------------------ |
| `/this/specific/file.yaml`    | Exact path from config root.                     |
| `all/this/directory/`         | Everything under the directory.                  |
| `*.template.yaml`             | Glob across path segments.                       |
| `!/bin/*.lint-me-anyway.yaml` | Negation — re-include a previously ignored path. |

`ignore` may be a multi-line scalar block or a list of strings.

## Presets

### `default`

```yaml
yaml-files:
  - "*.yaml"
  - "*.yml"
  - ".yamllint"

rules:
  anchors: enable
  braces: enable
  brackets: enable
  colons: enable
  commas: enable
  comments:
    level: warning
  comments-indentation:
    level: warning
  document-end: disable
  document-start:
    level: warning
  empty-lines: enable
  empty-values: disable
  float-values: disable
  hyphens: enable
  indentation: enable
  key-duplicates: enable
  key-ordering: disable
  line-length: enable
  new-line-at-end-of-file: enable
  new-lines: enable
  octal-values: disable
  quoted-strings: disable
  trailing-spaces: enable
  truthy:
    level: warning
```

### `relaxed`

```yaml
extends: default

rules:
  braces:
    level: warning
    max-spaces-inside: 1
  brackets:
    level: warning
    max-spaces-inside: 1
  colons:
    level: warning
  commas:
    level: warning
  comments: disable
  comments-indentation: disable
  document-start: disable
  empty-lines:
    level: warning
  hyphens:
    level: warning
  indentation:
    level: warning
    indent-sequences: consistent
  line-length:
    level: warning
    allow-non-breakable-inline-mappings: true
  truthy: disable
```

## Rules

Each rule below lists its checks and the keys accepted in its options mapping.

| Rule                      | Checks                                                                     | Options                                                                                                                                                        |
| ------------------------- | -------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `anchors`                 | Duplicate anchors, aliases referencing undeclared anchors, unused anchors. | `forbid-undeclared-aliases`, `forbid-duplicated-anchors`, `forbid-unused-anchors`                                                                              |
| `braces`                  | Use and spacing of flow mappings `{}`.                                     | `forbid`, `min-spaces-inside`, `max-spaces-inside`, `min-spaces-inside-empty`, `max-spaces-inside-empty`                                                       |
| `brackets`                | Use and spacing of flow sequences `[]`.                                    | `forbid`, `min-spaces-inside`, `max-spaces-inside`, `min-spaces-inside-empty`, `max-spaces-inside-empty`                                                       |
| `colons`                  | Spacing around `:`.                                                        | `max-spaces-before`, `max-spaces-after`                                                                                                                        |
| `commas`                  | Spacing around `,`.                                                        | `max-spaces-before`, `min-spaces-after`, `max-spaces-after`                                                                                                    |
| `comments`                | Comment formatting and spacing.                                            | `require-starting-space`, `ignore-shebangs`, `min-spaces-from-content`                                                                                         |
| `comments-indentation`    | Comments align with surrounding content's indentation.                     | (none)                                                                                                                                                         |
| `document-end`            | Presence of `...` end marker.                                              | `present`                                                                                                                                                      |
| `document-start`          | Presence of `---` start marker.                                            | `present`                                                                                                                                                      |
| `empty-lines`             | Maximum consecutive blank lines.                                           | `max`, `max-start`, `max-end`                                                                                                                                  |
| `empty-values`            | Forbid implicit-null values.                                               | `forbid-in-block-mappings`, `forbid-in-flow-mappings`, `forbid-in-block-sequences`                                                                             |
| `float-values`            | Restrict float syntax.                                                     | `require-numeral-before-decimal`, `forbid-scientific-notation`, `forbid-nan`, `forbid-inf`                                                                     |
| `hyphens`                 | Spacing after block-sequence `-`.                                          | `max-spaces-after`                                                                                                                                             |
| `indentation`             | Indent width and sequence indentation.                                     | `spaces` (int or `consistent`), `indent-sequences` (`true`/`false`/`whatever`/`consistent`), `check-multi-line-strings`                                        |
| `key-duplicates`          | Duplicate keys in a mapping.                                               | `forbid-duplicated-merge-keys`                                                                                                                                 |
| `key-ordering`            | Alphabetical key ordering inside mappings.                                 | `ignored-keys`                                                                                                                                                 |
| `line-length`             | Maximum line length.                                                       | `max`, `allow-non-breakable-words`, `allow-non-breakable-inline-mappings`                                                                                      |
| `new-line-at-end-of-file` | Trailing newline at EOF.                                                   | (none)                                                                                                                                                         |
| `new-lines`               | Line-ending style.                                                         | `type` (`unix`, `dos`, `platform`)                                                                                                                             |
| `octal-values`            | Restrict octal-number forms.                                               | `forbid-implicit-octal`, `forbid-explicit-octal`                                                                                                               |
| `quoted-strings`          | Whether and how scalars are quoted.                                        | `quote-type` (`any`/`single`/`double`), `required` (`true`/`false`/`only-when-needed`), `extra-required`, `extra-allowed`, `allow-quoted-quotes`, `check-keys` |
| `trailing-spaces`         | Trailing whitespace at end of line.                                        | (none)                                                                                                                                                         |
| `truthy`                  | Restrict bare truthy tokens (`yes`, `no`, `True`, …).                      | `allowed-values`, `check-keys`                                                                                                                                 |

Every rule additionally accepts `level: warning|error`, `ignore`, and `ignore-from-file`.

## Inline directives

Comment-based directives suppress rules at file, block, or line scope.

| Directive                                           | Scope                                         |
| --------------------------------------------------- | --------------------------------------------- |
| `# yamllint disable-file`                           | Whole file. Must appear on the first line.    |
| `# yamllint disable`                                | From this point until matching `enable`.      |
| `# yamllint enable`                                 | Resumes checks paused by `disable`.           |
| `# yamllint disable-line`                           | The same line, or the line below.             |
| `# yamllint disable rule:NAME [rule:NAME ...]`      | Restrict the block disable to specific rules. |
| `# yamllint enable rule:NAME [rule:NAME ...]`       | Restrict the resume to specific rules.        |
| `# yamllint disable-line rule:NAME [rule:NAME ...]` | Restrict the line disable to specific rules.  |

A directive cannot suppress YAML parser syntax errors.

## Environment variables

| Variable               | Effect                                                                                                 |
| ---------------------- | ------------------------------------------------------------------------------------------------------ |
| `YAMLLINT_CONFIG_FILE` | Path to a configuration file (consulted when no `-c`/`-d` and no project-local `.yamllint*` is found). |
| `XDG_CONFIG_HOME`      | Base for the user-level config at `$XDG_CONFIG_HOME/yamllint/config`.                                  |

## Python API

`yamllint.linter.run(input, config, filepath=None)` returns a generator of `LintProblem` objects.

`yamllint.config.YamlLintConfig(content=...)` builds a config from a YAML source string.

`LintProblem` attributes:

| Attribute | Description                                                     |
| --------- | --------------------------------------------------------------- |
| `line`    | 1-based line number.                                            |
| `column`  | 1-based column number.                                          |
| `desc`    | Human-readable problem description.                             |
| `rule`    | Rule identifier (e.g. `line-length`); `None` for parser errors. |
| `level`   | `"error"` or `"warning"`.                                       |

```python
import yamllint.config
import yamllint.linter

config = yamllint.config.YamlLintConfig("extends: default")
for problem in yamllint.linter.run(open("example.yaml"), config):
    print(problem.line, problem.rule, problem.desc)
```

## Editor and CI integrations

| Target               | Mechanism                                                                                                                         |
| -------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| Vim                  | ALE (default-enabled) or syntastic.                                                                                               |
| Neovim               | neomake (default-enabled).                                                                                                        |
| Emacs                | flycheck-yamllint.                                                                                                                |
| Visual Studio Code   | Marketplace extension.                                                                                                            |
| IntelliJ / JetBrains | Plugin repository.                                                                                                                |
| pre-commit framework | `repo: https://github.com/adrienverge/yamllint.git`, `id: yamllint`. `args:` accepts CLI flags (e.g. `[--strict, -c=.yamllint]`). |
| GitHub Actions       | Auto-detected; `-f github` also forces annotation output.                                                                         |
| GitLab CI            | `-f parsable` piped to a Code Climate JSON converter for code-quality reports.                                                    |
| Arcanist             | `.arclint` entry invoking `yamllint` with a parse regex.                                                                          |

## Official documentation map

| Page                    | URL                                                                            | Contents                                              |
| ----------------------- | ------------------------------------------------------------------------------ | ----------------------------------------------------- |
| Quickstart              | https://yamllint.readthedocs.io/en/stable/quickstart.html                      | Install, first run, basic CLI.                        |
| Configuration           | https://yamllint.readthedocs.io/en/stable/configuration.html                   | Config file, presets, ignore, locale.                 |
| Rules                   | https://yamllint.readthedocs.io/en/stable/rules.html                           | One section per rule with options and examples.       |
| Disable with comments   | https://yamllint.readthedocs.io/en/stable/disable_with_comments.html           | Inline directive syntax.                              |
| Development             | https://yamllint.readthedocs.io/en/stable/development.html                     | Python API: `run()`, `YamlLintConfig`, `LintProblem`. |
| Text-editor integration | https://yamllint.readthedocs.io/en/stable/text_editors.html                    | Vim, Emacs, VS Code, IntelliJ.                        |
| Software integration    | https://yamllint.readthedocs.io/en/stable/integration.html                     | pre-commit, GitHub Actions, GitLab, Arcanist.         |
| Character encoding      | https://yamllint.readthedocs.io/en/stable/character_encoding.html              | File-encoding overrides.                              |
| Source repository       | https://github.com/adrienverge/yamllint                                        | Issue tracker, releases, source.                      |
| Default preset (source) | https://github.com/adrienverge/yamllint/blob/master/yamllint/conf/default.yaml | Canonical `default` preset.                           |
| Relaxed preset (source) | https://github.com/adrienverge/yamllint/blob/master/yamllint/conf/relaxed.yaml | Canonical `relaxed` preset.                           |
