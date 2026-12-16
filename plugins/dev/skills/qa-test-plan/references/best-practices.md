# Best Practices

Guidelines for writing effective test documentation.

---

## Test Case Writing

**DO:**

- Be specific and unambiguous in every step
- Include an expected result for each step
- Test one thing per test case
- Use consistent naming conventions (TC-MODULE-NNN)
- Keep test cases maintainable — update as features change
- Include boundary values, nulls, and empty states

**DON'T:**

- Assume the reader has prior knowledge
- Make test cases too long (break into smaller cases)
- Skip preconditions or setup steps
- Forget edge cases and negative scenarios
- Leave expected results vague ("works correctly")

---

## Bug Reporting

**DO:**

- Provide clear, numbered reproduction steps anyone can follow
- Include screenshots, videos, or console logs
- Specify exact environment details (OS, browser version, build)
- Describe impact on users and business
- Link to Figma designs for UI bugs
- Check for duplicates before filing

**DON'T:**

- Report without verifiable reproduction steps
- Use vague descriptions ("it's broken")
- Skip environment or version details
- Forget to assign severity and priority
- Combine multiple bugs in one report

---

## Regression Testing

**DO:**

- Maintain the regression suite regularly (monthly review)
- Prioritize critical user paths and revenue-impacting features
- Run smoke tests frequently (daily or per build)
- Update the suite after each release (add new cases, remove obsolete ones)
- Investigate all failures — don't accept "known flaky" without a fix plan

**DON'T:**

- Skip regression before releases to save time
- Let the suite become outdated with stale test data
- Test everything every time (use tiered suites: smoke → targeted → full)
- Ignore failures in low-priority tests — they may signal deeper issues

---

## Test Plan Writing

**DO:**

- Define scope clearly: what's in AND what's out
- Set measurable entry/exit criteria
- Identify risks with specific mitigations
- Specify exact environments and test data needs
- Keep the plan updated as scope changes

**DON'T:**

- Write a plan so detailed it's never maintained
- Skip risk assessment
- Leave exit criteria vague ("when testing is done")
- Forget to include regression scope
