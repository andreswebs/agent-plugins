---
name: qa-test-plan
description: >
  Create test plans, manual test cases, regression test suites, bug reports, and
  Figma design validation checklists for QA. Use when the user asks to write a
  test plan, create test cases, build a regression suite, document a bug, validate
  UI against a Figma design, or mentions QA testing — even if they don't
  explicitly say "test plan" or "QA."
compatibility: Figma design validation requires a configured Figma MCP server. CLI scripts require `envsubst`.
---

# QA Test Plan

## Requirements

The CLI scripts in `scripts/` require:

- **`envsubst`** (from GNU gettext) — used to render template files into final output. Install via `brew install gettext` (macOS) or `apt-get install gettext` (Debian/Ubuntu).

## When to use

Use this skill when the user needs any of:

- A test plan for a feature or release
- Manual test cases with step-by-step instructions
- A regression test suite (smoke, targeted, or full)
- A bug report with reproducible steps
- UI validation against Figma designs

## Workflow

1. **Analyze** the request to determine the deliverable type
2. **Gather context** — ask clarifying questions only if critical information is missing (feature scope, environment, test type)
3. **Generate** the deliverable using the appropriate template from `assets/`
4. **Verify** completeness using the verification checklist below

## Deliverable templates

Load the relevant template from `assets/` and reference guide from `references/`:

| Deliverable      | Template(s)                                                                                                                                                                                                                                                                                                                                                                               | Reference                                                                |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| Test Plan        | [standard](assets/test-plan-standard.template.md), [lightweight](assets/test-plan-lightweight.template.md)                                                                                                                                                                                                                                                                                | [references/test-plan-templates.md](references/test-plan-templates.md)   |
| Test Cases       | [standard](assets/test-case-standard.template.md), [functional](assets/test-case-functional.template.md), [ui-visual](assets/test-case-ui-visual.template.md), [integration](assets/test-case-integration.template.md), [regression](assets/test-case-regression.template.md), [security](assets/test-case-security.template.md), [performance](assets/test-case-performance.template.md) | [references/test-case-templates.md](references/test-case-templates.md)   |
| Bug Report       | [standard](assets/bug-report-standard.template.md), [quick](assets/bug-report-quick.template.md), [ui-visual](assets/bug-report-ui-visual.template.md), [performance](assets/bug-report-performance.template.md), [security](assets/bug-report-security.template.md), [crash](assets/bug-report-crash.template.md)                                                                        | [references/bug-report-templates.md](references/bug-report-templates.md) |
| Regression Suite | [execution report](assets/regression-execution-report.template.md)                                                                                                                                                                                                                                                                                                                        | [references/regression-testing.md](references/regression-testing.md)     |
| Figma Validation | [ui validation](assets/figma-ui-validation.template.md), [ui bug report](assets/figma-ui-bug-report.template.md)                                                                                                                                                                                                                                                                          | [references/figma-validation.md](references/figma-validation.md)         |

## Naming conventions

- Test cases: `TC-[MODULE]-[NNN]` (e.g., `TC-LOGIN-001`)
- Bug reports: `BUG-[NNN]` (e.g., `BUG-234`)
- Test plans: `Test Plan: [Feature/Release Name]`

## Priority and severity

| Level | Priority           | Severity                            | Examples                   |
| ----- | ------------------ | ----------------------------------- | -------------------------- |
| P0    | Blocks release     | System crash, data loss, security   | Payment fails, auth broken |
| P1    | Fix before release | Major feature broken, no workaround | Search not working         |
| P2    | Fix next release   | Feature partial, workaround exists  | Filter missing option      |
| P3    | Fix when possible  | Cosmetic, rare edge case            | Typo, minor alignment      |

## Anti-patterns

| Avoid                              | Do instead                                      |
| ---------------------------------- | ----------------------------------------------- |
| Vague test steps ("test the form") | Specific actions with expected results per step |
| Missing preconditions              | Document all setup, accounts, data needed       |
| No test data provided              | Include sample data or generation instructions  |
| Generic bug titles ("bug in form") | Specific: "[Feature] issue when [action]"       |
| Skipping edge cases                | Include boundary values, empty states, nulls    |

## Verification checklist

Verify before delivering output:

**Test Plans:**

- [ ] Scope clearly defined (in-scope and out-of-scope)
- [ ] Entry/exit criteria specified
- [ ] Risks identified with mitigations

**Test Cases:**

- [ ] Each step has an expected result
- [ ] Preconditions documented
- [ ] Test data specified
- [ ] Priority assigned (P0–P3)

**Bug Reports:**

- [ ] Reproduction steps are specific and numbered
- [ ] Environment documented (OS, browser, build)
- [ ] Expected vs actual behavior described
- [ ] Severity and priority assigned

**Figma Validation:**

- [ ] Design specs extracted (dimensions, colors, typography)
- [ ] Each property compared: expected vs actual
- [ ] Discrepancies documented as bugs

## Output format

Generate all deliverables in Markdown for portability across tracking tools (Jira, Linear, GitHub Issues, Confluence, Notion, TestRail).

## Scripts

The `scripts/` directory provides CLI tools for generating test artifacts. Both scripts accept all inputs as flags (no interactive prompts) and output only the generated file path to stdout. They use `envsubst` to render the corresponding template files from `assets/` (see [Requirements](#requirements)).

**Generate a test case** (default template: `standard`):

```sh
scripts/generate-test-cases.sh \
  --id TC-LOGIN-001 \
  --title "Valid User Login" \
  --priority P0 \
  --type Functional \
  --template functional \
  --objective "Verify users can login with valid credentials" \
  --preconditions "User account exists|Browser cookies cleared" \
  --steps "Navigate to /login::Login page displays|Enter credentials::Fields accept input|Click Login::User redirected to /dashboard" \
  --output-dir ./test-cases
```

**Generate a bug report** (default template: `standard`):

```sh
scripts/create-bug-report.sh \
  --title "Login button unresponsive on mobile" \
  --severity High \
  --priority P1 \
  --os "iOS 17" \
  --browser "Safari 17" \
  --build "2.1.0-rc1" \
  --template quick \
  --description "Login button does not respond to taps on iPhone" \
  --expected "Button triggers authentication flow" \
  --actual "Nothing happens when button is tapped" \
  --steps "Open app on iPhone|Tap Login button|Observe no response" \
  --output-dir ./bugs
```

Run either script with `--help` for the full list of flags, or `--list-templates` to see available templates.

**Conventions:** Use `|` to separate multiple values (preconditions, steps). For test steps, use `action::expected` format within each pipe-delimited entry.

## Additional references

- [Best Practices](references/best-practices.md) — DO/DON'T guidelines for test writing and bug reporting
- [QA Process Workflow](references/qa-process-workflow.md) — End-to-end testing phases
- [Worktree Runs](references/worktree-runs.md): read when a plan or run tests a git repository; isolated, resettable copies per run, with `wt` when installed and `git worktree` otherwise
- Worked examples: [login test case](assets/example-login-test-case.template.md), [responsive test](assets/example-responsive-test-case.template.md), [bug report](assets/example-bug-report.template.md), [smoke suite](assets/example-smoke-test-suite.template.md), [execution report](assets/example-test-execution-report.template.md)
