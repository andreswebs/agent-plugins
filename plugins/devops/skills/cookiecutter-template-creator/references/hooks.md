# Cookiecutter hooks — full reference

Read this whenever the template needs to do anything beyond plain file rendering: conditional file removal, validation, git init, dependency installation, etc.

## What hooks are

Hooks are Python scripts (or shell scripts) that cookiecutter runs around generation. Two hook points:

- **`hooks/pre_gen_project.py`** — runs *before* any files are rendered. Used for input validation. Working directory is the cookiecutter user's CWD, not the template; `cookiecutter` variables are available via Jinja substitution in the script body.
- **`hooks/post_gen_project.py`** — runs *after* files are rendered. Working directory is the *generated project's root*. Used for conditional cleanup, git init, dependency install.

Both scripts are themselves rendered by Jinja before execution, so you can use `{{ cookiecutter.X }}` directly in them.

## File layout

```
my-template/
├── cookiecutter.json
├── hooks/
│   ├── pre_gen_project.py    # optional
│   └── post_gen_project.py   # optional
└── {{ cookiecutter.project_slug }}/
    └── ...
```

Both `.py` and `.sh` are supported. `.py` is more portable and recommended.

## Cancelling generation

If a hook exits with a non-zero status, cookiecutter aborts. Pre-gen failures prevent any files from being created. Post-gen failures leave the generated project in place but report the error.

```python
import sys
sys.exit(1)  # abort
```

For pre-gen validation, this is the standard pattern.

## Common recipes

### Pre-gen: validate a variable

```python
# hooks/pre_gen_project.py
import re
import sys

MODULE_REGEX = r"^[a-z][a-z0-9_]+$"
module_name = "{{ cookiecutter.package_name }}"

if not re.match(MODULE_REGEX, module_name):
    print(f"ERROR: {module_name!r} is not a valid Python module name.")
    print("Use lowercase letters, digits, and underscores; start with a letter.")
    sys.exit(1)
```

### Post-gen: conditionally remove files

The standard way to handle "include this only if user said yes". Files are always rendered; the hook deletes the ones that shouldn't have been included.

```python
# hooks/post_gen_project.py
import os
import shutil

REMOVE_PATHS = [
    "{% if not cookiecutter.use_docker %}Dockerfile{% endif %}",
    "{% if not cookiecutter.use_docker %}docker-compose.yml{% endif %}",
    "{% if cookiecutter.include_ci != 'github-actions' %}.github{% endif %}",
    "{% if cookiecutter.include_ci != 'gitlab-ci' %}.gitlab-ci.yml{% endif %}",
    "{% if not cookiecutter.use_pre_commit %}.pre-commit-config.yaml{% endif %}",
]

for path in REMOVE_PATHS:
    path = path.strip()
    if path and os.path.exists(path):
        if os.path.isdir(path):
            shutil.rmtree(path)
        else:
            os.remove(path)
```

The trick: each entry in `REMOVE_PATHS` evaluates to either a path string (when the condition is true) or an empty string (when false). Empty strings are skipped.

### Post-gen: initialize git

```python
# hooks/post_gen_project.py
import subprocess

if "{{ cookiecutter.init_git }}" == "True":
    subprocess.run(["git", "init"], check=True)
    subprocess.run(["git", "add", "."], check=True)
    subprocess.run(["git", "commit", "-m", "Initial commit from cookiecutter"], check=True)
```

Note the string comparison: cookiecutter booleans render as `"True"` / `"False"` strings inside the rendered hook.

### Post-gen: install dependencies

```python
# hooks/post_gen_project.py
import subprocess
import sys

if "{{ cookiecutter.install_deps }}" == "True":
    try:
        subprocess.run([sys.executable, "-m", "pip", "install", "-e", "."], check=True)
    except subprocess.CalledProcessError as e:
        print(f"WARNING: dependency install failed: {e}")
        # Don't sys.exit(1) — let the user keep the project even if install fails
```

### Combined pre-gen validator

```python
# hooks/pre_gen_project.py
import re
import sys

errors = []

if not re.match(r"^[a-z][a-z0-9_]+$", "{{ cookiecutter.package_name }}"):
    errors.append("package_name must be a valid Python module name")

if "{{ cookiecutter.author_email }}" and "@" not in "{{ cookiecutter.author_email }}":
    errors.append("author_email doesn't look like an email")

if errors:
    print("Validation failed:")
    for e in errors:
        print(f"  - {e}")
    sys.exit(1)
```

## Working directory gotchas

- **Post-gen** runs from the generated project's root directory. Use plain relative paths (`"Dockerfile"`, `".github/workflows/test.yml"`) — they resolve against the generated project.
- **Pre-gen** runs from the directory cookiecutter was invoked from, not the template. Don't try to read template files from pre-gen.
- Hooks themselves live in `hooks/` at the template root and are *not* copied into the generated project.

## Multi-platform considerations

- Prefer `.py` hooks over `.sh` — shell hooks won't work on Windows by default.
- Use `os.path` / `pathlib` instead of hardcoding `/` separators.
- For subprocess calls, be aware that some commands (`git`, `npm`, etc.) may not be on the user's PATH. Wrap in try/except and warn rather than fail.

## When NOT to use hooks

- **Simple substitutions** → use Jinja in the file directly.
- **Conditional file contents** → wrap the file body in `{% if %}...{% endif %}`.
- **Choosing between two versions of the same file** → wrap each variant inline with `{% if %}`.

Hooks shine for things Jinja can't do: removing files, running external commands, validating inputs against runtime state.
