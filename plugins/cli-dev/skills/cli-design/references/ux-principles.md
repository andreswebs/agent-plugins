# CLI UX Principles

## The Six Principles

| Principle           | What                     | When Violated                  | Fix                                                   |
| ------------------- | ------------------------ | ------------------------------ | ----------------------------------------------------- |
| **Familiarity**     | Use known conventions    | Users relearn basic operations | Follow standards (--help, verb-noun, common flags)    |
| **Discoverability** | Guide users to features  | Users can't find functionality | Add help text, prompts, examples, autocomplete        |
| **Feedback**        | Show system state        | Users unsure if action worked  | Confirmations, progress, state display                |
| **Clarity**         | Structure information    | Output is overwhelming         | Spacing, alignment, hierarchy, grouping               |
| **Flow**            | Minimize friction        | Users repeatedly interrupted   | Shortcuts, defaults, scriptability, interruptability  |
| **Forgiveness**     | Handle errors gracefully | Users afraid to experiment     | Clear errors, suggestions, confirmations, undo/cancel |

## Familiarity

**Core idea:** Don't reinvent conventions users already know.

### Standard Flags

```sh
--help, -h        # Always support
--version, -v     # For versioned tools
--verbose         # Detailed output
--quiet, -q       # Minimal output
--force, -f       # Skip confirmations
--dry-run         # Preview without executing
--no-color        # Disable color
```

### Command Patterns

```sh
# verb-noun
kubectl get pods

# noun-verb
gh repo create
gh issue list
docker container start

# Pick ONE pattern and use consistently
```

### Examples

- **GitHub CLI (`gh`)** - Mirrors Git conventions
- **LazyGit** - Single-letter keybindings that match mental models (c=commit, p=push)

## Discoverability

**Core idea:** Users shouldn't need docs for basic usage.

### Help Text Requirements

```txt
Minimal:
- Command syntax
- Common flags
- One example

Complete:
- All commands listed
- Flag descriptions
- Multiple examples
- Common use cases
```

### Interactive Prompts

```sh
# In addition to complex flags
tool create --name foo --type bar --region us-east

# Offer interactive mode
tool create
# → Name? foo
# → Type? (api/web/worker): api
# → Region? (us-east/us-west/eu): us-east
```

### Autocomplete

```txt
# Shell completion for commands/flags
gh <TAB>          # Shows: auth, repo, issue, pr...
gh pr <TAB>       # Shows: create, list, view...
```

### Examples

- **GitHub CLI** - `gh issue create` without flags launches guided prompts
- **LazyGit** - Press `?` anytime for help overlay
- **Warp** - Command palette with fuzzy search

## Feedback

**Core idea:** Never leave users guessing what happened.

### Types of Feedback

**Confirmation:**

```txt
✓ Repository created: https://github.com/user/repo
✓ 3 files staged
✗ Deploy failed: connection timeout
```

**Progress:**

```txt
Deploying to prod... (30s)
[████████░░] 80% complete
Analyzing 150/200 files...
```

**State Display:**

```txt
Current branch: main
Status: 2 files staged, 3 modified
Environment: production
```

### When to Show Feedback

| Operation Duration | Feedback Required                |
| ------------------ | -------------------------------- |
| <0.5s              | Confirmation only                |
| 0.5-2s             | Simple message ("Processing...") |
| 2-10s              | Progress indicator or spinner    |
| >10s               | Progress with details/percentage |

### Examples

- **Claude Code** - Live checklist shows task progress
- **GitHub CLI** - `✓ Pull request created at [URL]`
- **LazyGit** - Instant visual feedback when staging/unstaging

## Clarity

**Core idea:** Structure output for human scanning.

### Spacing & Grouping

Bad - wall of text:

```txt
Issues: #14 bug Update remote url #13 wontfix GitHub Enterprise #8 bug Add upgrade
```

Good - grouped and spaced:

```txt
Issues for owner/repo

#14  Update remote url if changed     (bug)
#13  Support GitHub Enterprise        (wontfix)
#8   Add easier upgrade command       (bug)
```

### Alignment

Bad:

```txt
Name: Alice (alice@example.com) Role: Admin
Name: Bob Johnson (bob@example.com) Role: User
```

Good:

```txt
Name   Email              Role
Alice  alice@example.com  Admin
Bob    bob@example.com    User
```

### Hierarchy

Use indentation to show structure:

```txt
Project: web-app
  Services:
    - api (running)
    - worker (stopped)
  Database:
    - postgres (running)
```

### Examples

- **GitHub CLI** - Column-aligned issue lists
- **Broot** - Indented directory tree with context
- **Warp** - Block-based output separation

## Flow

**Core idea:** Support both interactive and scripted usage.

### Dual Modes

Interactive - prompts for missing info:

```sh
deploy
# → Environment? prod
# → Confirm? y
```

Scripted - all flags provided:

```sh
deploy --env prod --yes
```

### Exit Codes (Critical for Flow)

Correct - CI/CD depends on this - Enables chaining:

```sh
example-command && next-step || handle-error

build && test && deploy
```

### Interruptability

```python
try:
    long_operation()
except KeyboardInterrupt:
    print("\n✗ Cancelled by user")
    cleanup()
    sys.exit(130)  # Standard SIGINT exit code
```

### Examples

- **LazyGit** - Fully keyboard-driven, no mouse required
- **Broot** - Fuzzy search, instant filtering
- **Warp** - Context-aware autocomplete

## Forgiveness

**Core idea:** Make it safe to explore and easy to recover.

### Clear Error Messages

Bad:

```txt
Error: invalid
```

Good:

```txt
Error: Invalid environment 'production'
Valid environments: dev, staging, prod
Usage: deploy <environment>
```

Better:

```txt
Error: Invalid environment 'production'
Valid environments: dev, staging, prod
Did you mean 'prod'?
Usage: deploy <environment>
```

### Confirmations for Danger

```python
if is_dangerous(action) and not args.force:
    confirm = input(f"⚠ This will delete {count} items. Continue? (y/N): ")
    if confirm.lower() != 'y':
        print("Cancelled")
        sys.exit(0)
```

### Suggestions

```txt
$ git statsu
git: 'statsu' is not a git command. See 'git --help'.

Did you mean this?
    status
```

### Examples

- **GitHub CLI** - Errors include next steps ("Run `gh auth login`")
- **Claude Code** - Asks before risky operations
- **LazyGit** - Confirmation before destructive operations

## Priority Matrix

| Priority | Principle       | Action               |
| -------- | --------------- | -------------------- |
| 1        | Discoverability | Add --help           |
| 2        | Flow            | Correct exit codes   |
| 3        | Forgiveness     | Clear error messages |
| 4        | Feedback        | Progress indicators  |
| 5        | Clarity         | Basic spacing        |
| 6        | Familiarity     | Standard flags       |

## Anti-Patterns by Principle

| Principle       | Anti-Pattern         | Impact                         |
| --------------- | -------------------- | ------------------------------ |
| Familiarity     | Custom flag names    | Users can't transfer knowledge |
| Discoverability | No --help            | Forces doc reading or guessing |
| Feedback        | Silent operations    | Anxiety, uncertainty           |
| Clarity         | Dense walls of text  | Information overload           |
| Flow            | No scripting support | Can't automate                 |
| Forgiveness     | Cryptic errors       | Users stuck, frustrated        |
