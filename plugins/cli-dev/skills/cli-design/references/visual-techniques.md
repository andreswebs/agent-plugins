# Visual Design Techniques for CLIs

## The Five Techniques

| Technique               | Purpose                     | When to Use              | Implementation Effort |
| ----------------------- | --------------------------- | ------------------------ | --------------------- |
| **Color**               | Semantic meaning, hierarchy | Status, errors, emphasis | Low (with library)    |
| **Spacing**             | Grouping, rhythm            | All output               | Minimal (built-in)    |
| **Layout**              | Structure, context          | Complex tools, TUIs      | Medium-High           |
| **Symbols**             | Fast signifiers             | Status, progress, types  | Low (Unicode/ASCII)   |
| **Structured Feedback** | Progress narrative          | Multi-step operations    | Low-Medium            |

## Color

### Semantic Color Palette

| Color  | Meaning   | Use For                    | Example                  |
| ------ | --------- | -------------------------- | ------------------------ |
| Green  | Success   | Completions, passing tests | `✓ Deploy successful`    |
| Red    | Error     | Failures, critical issues  | `✗ Connection failed`    |
| Yellow | Warning   | Cautions, deprecations     | `⚠ API deprecated`       |
| Blue   | Info      | Neutral information        | `→ Next step: run tests` |
| Gray   | Secondary | Timestamps, metadata       | `(2 minutes ago)`        |

### Implementation

Simple approach:

```python
#
def red(text): return f"\033[31m{text}\033[0m"
def green(text): return f"\033[32m{text}\033[0m"
def yellow(text): return f"\033[33m{text}\033[0m"
```

With library (recommended):

```python
from rich.console import Console
console = Console()
console.print("[green]✓ Success[/green]")
console.print("[red]✗ Error[/red]")
```

### Accessibility

```python
import sys
USE_COLOR = (
    '--no-color' not in sys.argv
    and sys.stdout.isatty()
    and os.getenv('NO_COLOR') is None
)

def colorize(text, color_code):
    if USE_COLOR:
        return f"\033[{color_code}m{text}\033[0m"
    return text
```

### Never Color Alone

Bad - color only:

```txt
[green]success[/green]
```

Good - symbol + color:

```txt
✓ Success  # Symbol works without color
```

## Spacing

### Vertical Spacing (Grouping)

Bad - no grouping"

```txt
Files changed:
src/main.py
src/utils.py
Tests passed:
test_main.py
test_utils.py
```

Good - blank lines group:

```txt
Files changed:
  src/main.py
  src/utils.py

Tests passed:
  test_main.py
  test_utils.py
```

### Horizontal Spacing (Alignment)

Bad:

```python
print(f"Name: {name} Email: {email} Role: {role}")
```

Good - column alignment:

```python
#
print(f"{name:<20} {email:<25} {role}")

# Output:
# Alice Smith          alice@example.com         Admin
# Bob Johnson          bob@example.com           User
```

### Indentation (Hierarchy)

```txt
Project: web-app
  Services:
    api: running
    worker: stopped
  Resources:
    cpu: 50%
    memory: 2GB
```

## Layout

### Sequential Layout (Simple CLIs)

Each operation is a block:

```txt
$ deploy dev
Deploying to dev...
✓ Build complete
✓ Tests passed
✓ Deployed

$ status
Environment: dev
Status: running
Uptime: 2 hours
```

### Panel Layout (TUIs)

```txt
┌─ Files ─────────┐  ┌─ Diff ──────────┐
│ • main.py       │  │ + def foo():    │
│   test.py       │  │ +   return 1    │
│   README.md     │  │                 │
└─────────────────┘  └─────────────────┘
```

### Status Bar Layout

Persistent status line (bottom of screen):

```txt
[main ↑ origin] • 2 staged, 1 modified • Press ? for help
```

## Symbols

### Common Symbols

| Symbol | Meaning   | Use For                 |
| ------ | --------- | ----------------------- |
| ✓      | Success   | Completed tasks         |
| ✗      | Failure   | Failed operations       |
| ⚠      | Warning   | Cautions                |
| →      | Next      | Navigation, suggestions |
| ↑↓     | Direction | Sorting, status         |
| ●      | Active    | Current selection       |
| ○      | Inactive  | Available options       |
| ▶      | Collapsed | Expandable sections     |
| ▼      | Expanded  | Collapsible sections    |
| …      | Loading   | In progress             |
| ⏱      | Time      | Duration, timestamps    |

### ASCII Fallbacks

Unicode support check:

```python
def check_unicode():
    try:
        '✓'.encode(sys.stdout.encoding)
        return True
    except:
        return False

USE_UNICODE = check_unicode()

CHECK = '✓' if USE_UNICODE else 'v'
CROSS = '✗' if USE_UNICODE else 'x'
ARROW = '→' if USE_UNICODE else '->'
```

### Progress Indicators

Simple spinner:

```python
symbols = ['|', '/', '-', '\\']
for i in count():
    print(f'\r{symbols[i % 4]} Processing...', end='')
```

Progress bar:

```txt
[████████░░] 80%
```

Step indicator:

```txt
[1/5] Building...
[2/5] Testing...
```

## Structured Feedback

### Checklist Pattern

```txt
Deployment checklist:
  ✓ Code built
  ✓ Tests passed
  ⏱ Uploading... (30s)
  ○ Deploy to prod
  ○ Smoke tests
```

### Phase Pattern

```txt
=== Phase 1: Build ===
Building application...
✓ Build complete (2.3s)

=== Phase 2: Test ===
Running test suite...
✓ 47 tests passed (5.1s)

=== Phase 3: Deploy ===
Deploying to production...
✓ Deployed (12s)
```

### Narrative Pattern

```txt
Starting deployment...
→ Validating configuration... ✓
→ Building Docker image... ✓
→ Pushing to registry... ✓
→ Updating services... ✓
Deployment complete!
```

## Visual Hierarchy

### Emphasis Levels

Primary (what happened):

```txt
✓ Deployment successful
```

Secondary (details):

```txt
  Deployed 3 services in 45s
```

Tertiary (metadata):

```txt
  (prod-us-east-1, 2024-01-15 14:30)
```

```txt
✓ Deployment successful
  Deployed 3 services in 45s
  (prod-us-east-1, 2024-01-15 14:30)
```

### Implementation

Using intensity:

```python
print(f"\033[1m✓ Deployment successful\033[0m")  # Bold
print(f"  Deployed 3 services")                   # Normal
print(f"\033[2m  (metadata)\033[0m")             # Dim
```

## Combining Techniques

### Example: Error Message

Uses: color, symbols, spacing, structure

```txt
✗ Deployment failed

  Error: Connection timeout after 30s

  Possible causes:
    • Network connectivity issues
    • Service not responding
    • Firewall blocking port 443

  Suggestions:
    → Check network: ping api.example.com
    → Retry with: deploy --timeout 60
    → View logs: logs show api

Need help? Run 'deploy --help'
```

### Example: Progress Display

Uses: symbols, color, structure

```txt
Deploying to production...

  [1/4] ✓ Build (2.3s)
  [2/4] ✓ Test (5.1s)
  [3/4] ⏱ Upload... (15s elapsed)
  [4/4] ○ Deploy

Estimated time remaining: 30s
```

## Quick Implementation Guide

### Minimal Visual Enhancement

Add just symbols for status:

```txt
print("✓ Success")
print("✗ Error")
print("⏱ Processing...")
```

### Basic Enhancement

Add color + symbols + spacing:

```python
def success(msg):
    print(f"\033[32m✓\033[0m {msg}")

def error(msg):
    print(f"\033[31m✗\033[0m {msg}", file=sys.stderr)

def info(msg):
    print(f"\033[34m→\033[0m {msg}")
```

Use grouping:

```python
print("Files changed:")
print()
for file in files:
    print(f"  {file}")
print()
```

### Full Enhancement

Use a library like `rich`:

```python
from rich.console import Console
from rich.progress import Progress

console = Console()

console.print("[green]✓[/green] Build complete")

with Progress() as progress:
    task = progress.add_task("Deploying...", total=100)
    for i in range(100):
        progress.update(task, advance=1)
```

## Platform Considerations

### TTY Detection

```python
if sys.stdout.isatty():
    # Interactive terminal - use colors, progress bars
    use_fancy_output()
else:
    # Piped/redirected - use plain text
    use_simple_output()
```

### Terminal Capabilities

```python
import os
import shutil

# Terminal width for wrapping
width = shutil.get_terminal_size().columns

# Color support
TERM = os.getenv('TERM', '')
supports_color = TERM not in ['dumb', ''] and sys.stdout.isatty()
```

## Anti-Patterns

| Anti-Pattern        | Fix                                |
| ------------------- | ---------------------------------- |
| Rainbow output      | Use 3-4 semantic colors max        |
| No spacing          | Add blank lines between groups     |
| Color-only meaning  | Always pair with symbols/text      |
| Ignoring --no-color | Check flag and TTY                 |
| Overuse of symbols  | Use consistently, not decoratively |
| No visual hierarchy | Use indentation, emphasis          |
