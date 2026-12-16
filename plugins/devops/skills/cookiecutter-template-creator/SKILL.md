---
name: cookiecutter-template-creator
description: Create new cookiecutter templates from scratch or convert existing projects into cookiecutter templates. Use this skill whenever the user mentions cookiecutter, project scaffolding, project templates, code generators, or wants to template-ize a repo so it can be reused with parameterized values. Also trigger when the user says things like "make this repo a template", "I want to generate new projects from this", "scaffold for X projects", or shares a project and asks how to parameterize it. Covers cookiecutter.json variables, Jinja2 templating in files and paths, choice/dict/boolean variables, pre/post-generation hooks, conditional file inclusion, and the _copy_without_render pattern.
---

# Cookiecutter Template Creator

This skill produces working cookiecutter templates — directories that can be passed directly to `cookiecutter` to generate new projects. The output is always a runnable template plus a README documenting the variables and usage.

## What cookiecutter is (quick mental model)

Cookiecutter takes a template directory and a set of answers, then renders a new project. A template has this minimum shape:

```
my-template/
├── cookiecutter.json                  # variable definitions + defaults
└── {{ cookiecutter.project_slug }}/   # the project to generate (name is templated)
    └── ...files, also templated...
```

When the user runs `cookiecutter my-template/`, they're prompted for each variable in `cookiecutter.json`, and every `{{ cookiecutter.<var> }}` token in file contents *and* file/directory names gets substituted with their answer. That's the whole core idea. Everything else (hooks, choice variables, conditional inclusion) is built on top.

## Workflow

Pick the path based on what the user is asking for:

### Path A — Creating a new template from scratch

1. **Interview the user** about what they want to generate. Don't dump a giant questionnaire — ask the smallest set that unblocks a useful draft:
   - What kind of project? (Python package, FastAPI service, React app, Terraform module, etc.)
   - What things should vary between generated projects? These become variables.
   - Any conditional pieces? (e.g., "include CI config only if user picks GitHub")
   - Any post-generation steps? (e.g., run `git init`, install deps, remove unused files)

2. **Sketch the variables first.** Draft `cookiecutter.json` before writing any file content. This forces clarity about what's parameterized vs. fixed. See the "Designing variables" section below.

3. **Build the templated project tree.** Create `{{ cookiecutter.project_slug }}/` and fill it with the actual project files, using `{{ cookiecutter.<var> }}` wherever something should be substituted. Use Jinja2 `{% if %}` blocks for inline conditionals.

4. **Add hooks only if needed.** Most templates don't need them. Add `hooks/pre_gen_project.py` or `hooks/post_gen_project.py` only when the user actually has a need (cleanup, validation, init scripts). See `references/hooks.md`.

5. **Write a README** at the template root explaining what the template generates, the variables, and how to run it.

6. **Test it.** Run `cookiecutter <template-path> --no-input` to make sure it renders without errors using defaults. If the user has cookiecutter installed locally, suggest they try it interactively.

### Path B — Converting an existing project into a template

1. **Identify what varies.** Read through the project (or ask the user) and list every value that would change between instantiations: project name, package name, author, license, database URL placeholders, ports, etc. These become cookiecutter variables.

2. **Identify what's optional.** Files or directories that only make sense for some users (e.g., `docker-compose.yml` only if they want Docker, `.github/workflows/` only on GitHub). These need either conditional Jinja blocks at the top of files (skipping the whole file via `_copy_without_render` won't help here — see `references/advanced.md` for the post-hook removal pattern), or removal in a post-gen hook.

3. **Copy the project into `{{ cookiecutter.project_slug }}/`** and rename templated paths. For example, if the original has `mypackage/__init__.py`, rename the `mypackage` directory to `{{ cookiecutter.package_name }}`.

4. **Substitute values in file contents.** Walk through each file replacing concrete values with `{{ cookiecutter.<var> }}`. Be careful with:
   - Strings that look like Jinja already (e.g., template engines in the source code — see "Escaping Jinja" below).
   - Binary files (images, fonts) — cookiecutter will try to render them as text and corrupt them. Add their paths to `_copy_without_render`.

5. **Write `cookiecutter.json` and a README**, then test as in Path A.

## Designing variables

`cookiecutter.json` is a flat JSON object. Order matters — variables are prompted in declaration order, and later variables can reference earlier ones as their default via Jinja expressions.

### Variable types

| Type | Syntax in cookiecutter.json | Example |
|---|---|---|
| String | `"key": "default value"` | `"author_name": "Your Name"` |
| Choice | `"key": ["option1", "option2"]` (first = default) | `"license": ["MIT", "Apache-2.0", "GPL-3.0", "Proprietary"]` |
| Boolean | `"key": true` or `"key": false` (yes/no prompt) | `"use_docker": false` |
| Computed | `"key": "{{ cookiecutter.other_var|some_filter }}"` | `"project_slug": "{{ cookiecutter.project_name.lower().replace(' ', '-') }}"` |
| Dict | `"key": {"nested": "value"}` (not prompted, accessed in templates) | `"_metadata": {"version": "1.0"}` |
| Private | keys starting with `_` are not prompted | `"_copy_without_render": ["*.png"]` |

### Naming conventions

- Use `snake_case` for variable names — they become Python attribute access in Jinja (`cookiecutter.project_slug`).
- Pair a human-readable variable with a derived slug: `project_name` → `project_slug` (auto-derived).
- Put the most-asked variables first. Users hit Enter to accept defaults faster when the important questions come early.

### Special private keys

- `_copy_without_render`: list of glob patterns whose contents are copied verbatim (no Jinja rendering). Essential for binary files and for templates that themselves contain `{{ }}` syntax (e.g., Jinja, Mustache, Vue, Angular).
- `_extensions`: list of Jinja extensions to enable. Rarely needed.
- `_new_lines`: line-ending override.

Full reference: `references/variables.md`.

## Jinja2 in templates

Cookiecutter renders files and paths through Jinja2. Three syntax forms matter:

```jinja
{{ cookiecutter.project_name }}          # substitution
{% if cookiecutter.use_docker %}...{% endif %}   # conditional
{{ cookiecutter.author|lower }}          # filter
```

### Templating file and directory names

The top-level directory inside the template must be named with the slug variable, e.g. `{{ cookiecutter.project_slug }}/`. Any file or directory below it can also have a templated name:

```
{{ cookiecutter.project_slug }}/
├── {{ cookiecutter.package_name }}/
│   └── __init__.py
└── tests/
    └── test_{{ cookiecutter.package_name }}.py
```

### Conditional file inclusion

Cookiecutter doesn't have native "skip this file" syntax. Three options, in order of preference:

1. **Empty-file rendering**: wrap the file's *entire content* in a Jinja conditional. If the condition is false, the file is created but empty. Fine for things like an empty `.env.example`.
2. **Post-gen hook removal** (most common for real conditional inclusion): include the file unconditionally, then have `hooks/post_gen_project.py` delete it when the variable says it shouldn't exist. See `references/hooks.md`.
3. **Templated directory names that evaluate to empty**: a directory named `{% if cookiecutter.use_docker %}docker{% endif %}` will be created with an empty name if the condition is false — cookiecutter then skips creating the directory. Works but is fragile and confusing; prefer option 2.

### Escaping Jinja

If a template file *itself* contains Jinja syntax (e.g., you're templating a Flask app and the source `base.html` has `{{ url_for(...) }}` in it), use raw blocks:

```jinja
{% raw %}
{{ url_for('index') }}
{% endraw %}
```

Or list the file in `_copy_without_render`.

## Output: what you deliver

Always produce:

1. The template directory with this layout:
   ```
   <template-name>/
   ├── cookiecutter.json
   ├── README.md                          # what the template does, variables, usage
   ├── {{ cookiecutter.project_slug }}/   # the project to render
   │   └── ...
   └── hooks/                             # only if needed
       ├── pre_gen_project.py
       └── post_gen_project.py
   ```

2. A short message to the user covering:
   - How to run the template: `cookiecutter <path-or-url>`
   - The variables and what each controls
   - Any conditional behavior worth noting
   - How to test it: `cookiecutter <template-path> --no-input` for a default render

## Reference files

Read these when the situation calls for it — don't load them upfront.

- **`references/variables.md`** — Full reference on variable types, including dict variables, computed defaults, the `__prompts__` user-facing labels feature, and Click-style validation. Read when designing non-trivial variable schemas.
- **`references/hooks.md`** — Pre- and post-generation hooks: when to use them, the `sys.exit(1)` cancellation pattern, working-directory semantics, common recipes (conditional file removal, git init, dependency install, validation). Read whenever the user needs anything beyond plain file rendering.
- **`references/advanced.md`** — Custom Jinja extensions, `_extensions`, nested templates, templating binary files, multi-template repos, replay files, and integrating with CI. Read only when the basics aren't enough.

## Common pitfalls to avoid

- **Forgetting to template the top-level directory name.** It must be `{{ cookiecutter.project_slug }}/` or similar — not the literal template name. This is the #1 mistake.
- **Letting binary files be rendered.** PNG, JPG, ICO, font files, anything non-text — list under `_copy_without_render` or the generated project will be corrupted.
- **Hardcoded paths in hooks.** Hooks run from inside the generated project directory (post-gen) or from the template directory (pre-gen). Use relative paths and `os.getcwd()` cautiously. See `references/hooks.md`.
- **Variable order that breaks defaults.** If `project_slug` defaults to a transformation of `project_name`, `project_name` must come first in `cookiecutter.json`.
- **Overusing hooks.** Hooks add complexity and run arbitrary Python. If a Jinja conditional in the file would work, prefer that.

## Quick example: a minimal Python package template

To anchor the model: here's what the simplest useful template looks like end-to-end.

**`cookiecutter.json`:**
```json
{
  "project_name": "My Package",
  "package_name": "{{ cookiecutter.project_name.lower().replace(' ', '_').replace('-', '_') }}",
  "project_slug": "{{ cookiecutter.project_name.lower().replace(' ', '-') }}",
  "author_name": "Your Name",
  "author_email": "you@example.com",
  "license": ["MIT", "Apache-2.0", "BSD-3-Clause", "Proprietary"],
  "use_pytest": true,
  "_copy_without_render": ["*.png", "*.ico"]
}
```

**`{{ cookiecutter.project_slug }}/pyproject.toml`:**
```toml
[project]
name = "{{ cookiecutter.package_name }}"
version = "0.1.0"
description = ""
authors = [{name = "{{ cookiecutter.author_name }}", email = "{{ cookiecutter.author_email }}"}]
license = "{{ cookiecutter.license }}"
```

**`{{ cookiecutter.project_slug }}/{{ cookiecutter.package_name }}/__init__.py`:**
```python
__version__ = "0.1.0"
```

That's enough to render a working Python package. Build up from this shape.
