# Cookiecutter — advanced topics

Read this only when the basics in SKILL.md aren't enough. Topics:
1. Custom Jinja extensions and filters
2. Templating files that themselves contain Jinja syntax
3. Nested / chained templates
4. Multi-template repos (one repo, multiple templates)
5. Replay files and `--no-input` automation
6. Binary file handling beyond `_copy_without_render`
7. Running cookiecutter in CI

## 1. Custom Jinja extensions and filters

Built-in extensions cover most needs (see `references/variables.md` for the list). For custom logic, write your own extension:

```python
# my_extension.py — install separately, then reference by import path in _extensions
from jinja2.ext import Extension

class MyExtension(Extension):
    def __init__(self, environment):
        super().__init__(environment)
        environment.filters["shout"] = lambda s: s.upper() + "!"
```

```json
{
  "_extensions": ["my_extension.MyExtension"],
  "project_motto": "{{ cookiecutter.project_name|shout }}"
}
```

The extension module must be importable in the Python environment running cookiecutter. This generally means publishing it to PyPI or installing in editable mode, which is a high bar — only worth it for templates shared across many teams.

For one-off templates, a post-gen hook that runs a string transformation is simpler.

## 2. Templating files that themselves contain Jinja (or Mustache, Vue, Angular)

If the source code in your template uses `{{ }}` for its own templating, cookiecutter will try to substitute those tokens too and either fail or produce wrong output. Three solutions:

### Option A: `{% raw %}` blocks
Wrap the conflicting section:
```jinja
{% raw %}
<h1>{{ title }}</h1>
{% endraw %}
```
Good for small snippets. Annoying for whole files.

### Option B: `_copy_without_render`
Add the file's path to the list in `cookiecutter.json`:
```json
{"_copy_without_render": ["templates/*.html", "src/views/*.vue"]}
```
The file is copied byte-for-byte with no Jinja processing. Use this for whole files / directories.

### Option C: Change the Jinja delimiters
Less common, but you can configure cookiecutter to use different delimiters via the `_jinja2_env_vars` private key:
```json
{
  "_jinja2_env_vars": {
    "block_start_string": "[%",
    "block_end_string": "%]",
    "variable_start_string": "[[",
    "variable_end_string": "]]"
  }
}
```
Now `[[ cookiecutter.X ]]` is used instead of `{{ cookiecutter.X }}`. Powerful but surprising; reserve for templates where escaping every block would be painful.

## 3. Nested / chained templates

A template's post-gen hook can call cookiecutter again to layer another template on top. Pattern:

```python
# hooks/post_gen_project.py
from cookiecutter.main import cookiecutter

if "{{ cookiecutter.add_frontend }}" == "True":
    cookiecutter(
        "https://github.com/example/react-frontend-template",
        no_input=True,
        extra_context={"app_name": "{{ cookiecutter.project_name }}"},
        output_dir=".",
    )
```

Useful for monorepos or modular project generators. Keep each child template independently runnable so they remain useful on their own.

## 4. Multi-template repos

A single git repo with multiple templates uses a `cookiecutter.json` at the *repo root* and a `--directory` flag to pick one:

```
my-templates/
├── python-package/
│   ├── cookiecutter.json
│   └── {{ cookiecutter.project_slug }}/
└── go-service/
    ├── cookiecutter.json
    └── {{ cookiecutter.project_slug }}/
```

Then: `cookiecutter https://github.com/me/my-templates --directory=python-package`.

No special config needed on the cookiecutter side — just the layout and the `--directory` flag at invocation time. Document it in the README.

## 5. Replay files and `--no-input`

Every cookiecutter run saves answers to `~/.cookiecutter_replay/<template-name>.json`. To regenerate with the same answers: `cookiecutter --replay <template>`. To regenerate non-interactively from a context file: `cookiecutter --no-input <template> --config-file <path-to-context.yaml>`.

This matters for:
- **CI test runs**: generate a project from your template in CI to make sure it renders and the generated project's tests pass. Use `--no-input` with sane defaults.
- **Scripted regeneration**: when a team wants to regenerate updated boilerplate after the template evolves.

## 6. Binary file handling beyond `_copy_without_render`

`_copy_without_render` handles most binary files, but watch for:
- **Files with no extension** (e.g., a `LICENSE` file in your template that happens to be binary, or a `Procfile`). Globs in `_copy_without_render` match against paths, so list the exact name: `_copy_without_render: ["LICENSE"]`.
- **Generated files that are large**. If a template ships a large reference asset, consider not shipping it at all — instead, have a post-gen hook download it.

## 7. Running cookiecutter in CI

To verify a template generates correctly on every commit:

```yaml
# .github/workflows/test-template.yml
name: Test template
on: [push, pull_request]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: {python-version: "3.12"}
      - run: pip install cookiecutter
      - run: cookiecutter . --no-input --output-dir /tmp/generated
      - run: cd /tmp/generated/* && <whatever validates the generated project>
```

Add multiple test runs with different variable combinations to cover conditional paths:
```yaml
      - run: cookiecutter . --no-input --output-dir /tmp/with-docker use_docker=true
      - run: cookiecutter . --no-input --output-dir /tmp/no-docker use_docker=false
```

`key=value` pairs after the template path override `cookiecutter.json` defaults.

## Reference: cookiecutter CLI flags worth knowing

| Flag | Effect |
|---|---|
| `--no-input` | Use all defaults; don't prompt |
| `--output-dir DIR` | Where to put the generated project |
| `--directory PATH` | Subdirectory within the template repo to use |
| `--checkout REV` | Git ref to check out (branch, tag, commit) |
| `--config-file PATH` | YAML config with default answers |
| `--replay` | Reuse last invocation's answers |
| `--overwrite-if-exists` | Replace the output dir if it exists |
| `-f`, `--no-input -f` | Force overwrite + no prompt — useful in CI |
| `key=value` | Override individual variables, can be repeated |
