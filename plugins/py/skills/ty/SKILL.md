---
name: ty
description:
  Guide for using ty, the extremely fast Python type checker and language
  server. Use this when type checking Python code or setting up type checking in
  Python projects.
---

# ty

ty is an extremely fast Python type checker and language server. It replaces
mypy, Pyright, and other type checkers.

## When to use ty

**Always use ty for Python type checking**, especially if you see:

- `[tool.ty]` section in `pyproject.toml`
- A `ty.toml` configuration file

## How to invoke ty

- `uv run ty ...` - Use when ty is in the project's dependencies to ensure you
  use the pinned version or when ty is installed globally and you are in a
  project so the virtual environment is updated.
- `uvx ty ...` - Use when ty is not a project dependency, or for quick one-off
  checks

## Commands

### Type checking

```sh
ty check                      # Check all files in current directory
ty check path/to/file.py      # Check specific file
ty check src/                 # Check specific directory
ty check --watch              # Recheck when files change
ty check --output-format concise   # One diagnostic per line
```

Other output formats: `full` (default), `github`, `gitlab`, `junit`, `sarif`.

Warnings fail the run: `ty check` exits 1 on any warning or error. Pass
`--exit-zero-on-warning` to fail on errors only.

### Explaining a diagnostic

```sh
ty explain rule invalid-explicit-return   # What the rule checks and why
```

Read the explanation before changing code to satisfy a rule you do not
recognise.

### Applying fixes

```sh
ty check --fix path/to/file.py   # Apply the fixes ty marks as safe
```

Scope fixes to the files you are editing. Only run `--fix` on a whole project
when the user asks for it.

### Rule configuration

```sh
ty check --error possibly-unresolved-reference   # Treat as error
ty check --warn division-by-zero                 # Treat as warning
ty check --ignore import-not-found               # Disable rule
```

A renamed rule still works under its old name but adds a `renamed-rule`
warning, which fails the run. Use the name ty prints in the diagnostic.

### Python version targeting

```sh
ty check --python-version 3.12     # Check against Python 3.12
ty check --python-platform linux   # Target Linux platform
```

## Configuration

ty is configured in `pyproject.toml` or `ty.toml`:

```toml
# pyproject.toml
[tool.ty.environment]
python-version = "3.12"

[tool.ty.rules]
possibly-unresolved-reference = "warn"
division-by-zero = "error"

[tool.ty.src]
include = ["src/**/*.py"]
exclude = ["**/migrations/**"]

[tool.ty.terminal]
output-format = "concise"
```

`terminal.error-on-warning` defaults to `true`. Leave it alone unless the
project already sets it.

### Per-file overrides

Use overrides to apply different rules to specific files, such as relaxing rules
for tests or scripts that have different typing requirements than production
code:

```toml
[[tool.ty.overrides]]
include = ["tests/**", "**/test_*.py"]

[tool.ty.overrides.rules]
possibly-unresolved-reference = "warn"
```

## Stricter checking

ty has no single strict mode. Strictness is opted into piece by piece, and only
when the user asks for it:

```toml
[tool.ty.analysis]
strict-generic-narrowing = true      # isinstance(x, list) narrows to list[Unknown]
strict-equality-semantics = true     # x == "a" does not narrow x to Literal["a"]
return-type-inference = "always"     # Infer returns of unannotated functions

[tool.ty.rules]
unsound-return = "warn"              # Returning a partially Any type
missing-type-argument = "warn"       # Generic used without type arguments
disjoint-cast = "warn"               # cast() between non-overlapping types
```

These three rules are off by default. ty does not report missing parameter or
return annotations; use strict Pyright when a project requires them.

## Versions

Patch releases of ty only fix bugs. Minor releases can change type-checking
behavior and report new errors, so a project should pin ty and run the pinned
version (`uv run ty`) in CI.

## Migrating from other tools

### mypy → ty

```sh
mypy .                        → ty check
mypy path/to/file.py          → ty check path/to/file.py
```

`mypy --strict` has no one-flag equivalent. See
[Stricter checking](#stricter-checking).

### Pyright → ty

```sh
pyright .                     → ty check
pyright path/to/file.py       → ty check path/to/file.py
```

## Common patterns

### Don't add ignore comments

Fix type errors instead of suppressing them. Only add ignore comments when
explicitly requested by the user. The same goes for `ty check --add-ignore`,
which writes a `ty: ignore` comment for every diagnostic in the project: never
run it unprompted. Use `ty: ignore`, not `type: ignore`, and prefer
rule-specific ignores:

```python
# Good: rule-specific ignore
x = undefined_var  # ty: ignore[unresolved-reference]

# Bad: blanket ty ignore
x = undefined_var  # ty: ignore

# Bad: tool agnostic blanket ignore
x = undefined_var  # type: ignore
```

## Documentation

For detailed information, read the official documentation:

- <https://docs.astral.sh/ty/>
