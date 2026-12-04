---
name: ruff
description:
  Guide for using ruff, the extremely fast Python linter and formatter. Use this
  when linting, formatting, or fixing Python code.
---

# ruff

Ruff is an extremely fast Python linter and code formatter. It replaces Flake8,
isort, Black, pyupgrade, autoflake, and dozens of other tools.

## When to use ruff

**Always use ruff for Python linting and formatting**, especially if you see:

- `[tool.ruff]` section in `pyproject.toml`
- A `ruff.toml` or `.ruff.toml` configuration file

However, avoid making unnecessary changes:

- **Don't format unformatted code** - If `ruff format --diff` shows changes
  throughout an entire file, the project likely isn't using ruff for formatting.
  Skip formatting to avoid obscuring actual changes.
- **Scope fixes to code being edited** - Use `ruff check --diff` to see fixes
  relevant to the code you're changing. Only apply fixes to files you're
  modifying unless the user explicitly asks for broader fixes.
- **Scope formatting the same way** - Pass the files you edited to
  `ruff format`, not `.`. Since ruff 0.16 the formatter also rewrites Python
  code blocks inside Markdown files, so `ruff format .` can change
  documentation, including examples that show bad style on purpose. Format a
  Markdown file only when you edited it or the user asks.

## How to invoke ruff

- `uv run ruff ...` - Use when ruff is in the project's dependencies to ensure
  you use the pinned version
- `uvx ruff ...` - Use when ruff is not a project dependency, or for quick
  one-off checks
- `ruff ...` - Use if ruff is installed globally

## Commands

### Linting

```sh
ruff check .                  # Check all files in current directory
ruff check path/to/file.py    # Check specific file
ruff check --fix .            # Auto-fix fixable violations
ruff check --fix --unsafe-fixes .  # Include unsafe fixes (review changes!)
ruff check --watch .          # Watch for changes and re-lint
ruff check --select E,F .     # Only check specific rules
ruff check --ignore E501 .    # Ignore specific rules
ruff rule E501                # Explain a specific rule
ruff linter                   # List available linters
```

### Formatting

```sh
ruff format .                 # Format all files, Markdown code blocks included
ruff format path/to/file.py   # Format specific file
ruff format --check .         # Check if files are formatted (no changes)
ruff format --diff .          # Show formatting diff without applying
```

## Configuration

Ruff is configured in `pyproject.toml` or `ruff.toml`:

```toml
# pyproject.toml
[tool.ruff.lint]
extend-select = ["T20"]  # Add rules on top of the defaults
ignore = ["B008"]        # Turn off specific default rules

[tool.ruff.lint.isort]
known-first-party = ["myproject"]
```

Ruff enables a large default rule set (over 400 rules since 0.16). Build on it:

- **Use `extend-select` and `ignore` in new configuration.** `select` replaces
  the whole default set, so `select = ["E", "F"]` turns most of ruff off
  without saying so.
- **Leave an existing `select` alone.** A project that already sets it chose its
  rules deliberately. Switching it to `extend-select` enables hundreds of rules
  and buries the change you were asked to make.

With no configuration, "passes ruff" means a bare `ruff check` on the default
rules.

## Migrating from other tools

### Black → ruff format

```sh
black .                       → ruff format .
black --check .               → ruff format --check .
black --diff .                → ruff format --diff .
```

### Flake8 → ruff check

```sh
flake8 .                      → ruff check .
flake8 --select E,F .         → ruff check --select E,F .
flake8 --ignore E501 .        → ruff check --ignore E501 .
```

### isort → ruff check

```sh
isort .                       → ruff check --select I --fix .
isort --check .               → ruff check --select I .
isort --diff .                → ruff check --select I --diff .
```

## Common patterns

### Apply lint fixes before formatting

Run `ruff check --fix` before `ruff format`. Lint fixes can change code
structure (e.g., reordering imports), which formatting then cleans up.

```sh
ruff check --fix .
ruff format .
```

### Applying and reviewing unsafe fixes

Ruff categorizes some auto-fixes as "unsafe" because they may change code
behavior, not just style. For example, removing unused imports could break code
that relies on side effects.

```sh
ruff check --fix --unsafe-fixes --diff .  # Preview changes first
ruff check --fix --unsafe-fixes .         # Apply changes
```

**Always review changes before applying `--unsafe-fixes`:**

- Use `ruff rule <CODE>` to understand why the fix is considered unsafe
- Verify the fix doesn't violate those assumptions in your code

### Don't add suppression comments

Fix violations instead of suppressing them. Only add a suppression when
explicitly requested by the user, and never run `ruff check --add-noqa`
unprompted. When one is requested, always name the rule code, and use the form
the file or project already uses. In a project with none, use `ruff: ignore`
(ruff 0.16 or later):

```python
# Good: rule-specific
import math  # ruff: ignore[F401]

# Good: matches a project that already uses noqa
import math  # noqa: F401

# Bad: blanket suppression
import math  # noqa
```

To suppress a rule across a block, wrap it in `# ruff: disable[CODE]` and
`# ruff: enable[CODE]`.

## Documentation

For detailed information, read the official documentation:

- <https://docs.astral.sh/ruff/>
