# Cookiecutter variables — full reference

Read this when designing non-trivial variable schemas.

## All variable types

### String variables
The default. User is prompted, default value shown in brackets.
```json
{"author_name": "Your Name"}
```

### Choice variables
A JSON array. First element is the default. User picks by number.
```json
{"license": ["MIT", "Apache-2.0", "GPL-3.0", "Proprietary"]}
```
Access in templates: `{{ cookiecutter.license }}` resolves to the chosen string.

### Boolean variables (yes/no)
True or false JSON values produce a yes/no prompt. Result is a Python `True`/`False` in Jinja.
```json
{"use_docker": false}
```
Use in conditionals:
```jinja
{% if cookiecutter.use_docker %}
FROM python:3.12-slim
{% endif %}
```

### Computed / derived variables
Default value is a Jinja expression referencing earlier variables. The user is still prompted (and can override) unless you suppress the prompt.
```json
{
  "project_name": "My Project",
  "project_slug": "{{ cookiecutter.project_name.lower().replace(' ', '-') }}",
  "package_name": "{{ cookiecutter.project_slug.replace('-', '_') }}"
}
```

### Dict variables
JSON objects. Not prompted, but accessible in templates. Useful for grouping config.
```json
{
  "_metadata": {
    "schema_version": "1.0",
    "generated_by": "cookiecutter"
  }
}
```
Access: `{{ cookiecutter._metadata.schema_version }}`

### Private variables (`_` prefix)
Not prompted. Used for template configuration or for values you want to set programmatically but not expose to users.
```json
{"_template_version": "2.0"}
```

## Special private keys

### `_copy_without_render`
Glob patterns matched against paths *inside* `{{ cookiecutter.project_slug }}/`. Files matching are copied verbatim — no Jinja rendering. Essential for:
- Binary files: images, fonts, compiled assets
- Files that contain Jinja-like syntax that you don't want substituted (e.g., other templating engines)

```json
{
  "_copy_without_render": [
    "*.png",
    "*.jpg",
    "*.ico",
    "*.woff2",
    "templates/*.html",
    "ansible/**/*.j2"
  ]
}
```

The patterns are evaluated against the post-render path (so use the rendered names, not `{{ cookiecutter.X }}` placeholders).

### `_extensions`
List of Jinja2 extensions to enable. Built-in cookiecutter extensions include:
- `cookiecutter.extensions.JsonifyExtension` — adds a `jsonify` filter
- `cookiecutter.extensions.RandomStringExtension` — adds `random_ascii_string(n)`
- `cookiecutter.extensions.SlugifyExtension` — adds a `slugify` filter
- `cookiecutter.extensions.UUIDExtension` — adds `uuid4()`
- `jinja2_time.TimeExtension` — adds `{% now 'utc' %}` for current time

```json
{
  "_extensions": [
    "cookiecutter.extensions.SlugifyExtension",
    "jinja2_time.TimeExtension"
  ]
}
```

Then in templates: `{{ cookiecutter.project_name|slugify }}` or `{% now 'utc', '%Y' %}`.

### `_new_lines`
Override line endings in generated files. Defaults to OS default. Set to `"\n"` for forced Unix line endings, useful for cross-platform templates.

### `__prompts__` (note: double underscore)
Customize the human-facing prompt text without changing variable names. Maps variable name → prompt string. For choice variables, you can also map each choice to a friendlier label.

```json
{
  "project_name": "My Project",
  "license": ["MIT", "Apache-2.0", "Proprietary"],
  "__prompts__": {
    "project_name": "What's the project called?",
    "license": {
      "__prompt__": "Pick a license:",
      "MIT": "MIT (permissive)",
      "Apache-2.0": "Apache 2.0 (permissive, patent grant)",
      "Proprietary": "Closed source"
    }
  }
}
```

## Validation (cookiecutter 2.2+)

You can add validation rules per variable using a `__validators__` block — uses Click-style validation. Less commonly used; most templates validate in `hooks/pre_gen_project.py` instead. If the user wants strict validation, prefer the hook approach for portability.

## Ordering rules

- Variables are prompted in declaration order in `cookiecutter.json`.
- A variable can reference earlier-declared variables in its default expression. It cannot reference later ones.
- Private (`_`) and dict variables don't affect prompt order — they're skipped.
- `__prompts__` itself isn't prompted.

## Common variable patterns

### Project name → slug → package name
The most common chain. Each derived from the previous.
```json
{
  "project_name": "My Cool Project",
  "project_slug": "{{ cookiecutter.project_name.lower().replace(' ', '-').replace('_', '-') }}",
  "package_name": "{{ cookiecutter.project_slug.replace('-', '_') }}"
}
```

### Version with current year
```json
{
  "_extensions": ["jinja2_time.TimeExtension"],
  "year": "{% now 'utc', '%Y' %}",
  "copyright_holder": "Your Name"
}
```

### Mutually exclusive features via choice
Rather than multiple booleans that might conflict, use one choice variable:
```json
{
  "database": ["postgresql", "mysql", "sqlite", "none"]
}
```
Then in templates: `{% if cookiecutter.database == 'postgresql' %}...{% endif %}`.

### Optional dependency groups
```json
{
  "include_docker": false,
  "include_ci": ["github-actions", "gitlab-ci", "none"],
  "include_pre_commit": true
}
```
Pair each with conditional file removal in a post-gen hook.
