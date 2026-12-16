# Bug Report Templates

Standard templates for clear, reproducible, actionable bug documentation.

---

## Templates

| Template               | File                                                                                      |
| ---------------------- | ----------------------------------------------------------------------------------------- |
| Standard Bug Report    | [assets/bug-report-standard.template.md](../assets/bug-report-standard.template.md)       |
| Quick Bug Report       | [assets/bug-report-quick.template.md](../assets/bug-report-quick.template.md)             |
| UI/Visual Bug Report   | [assets/bug-report-ui-visual.template.md](../assets/bug-report-ui-visual.template.md)     |
| Performance Bug Report | [assets/bug-report-performance.template.md](../assets/bug-report-performance.template.md) |
| Security Bug Report    | [assets/bug-report-security.template.md](../assets/bug-report-security.template.md)       |
| Crash/Error Bug Report | [assets/bug-report-crash.template.md](../assets/bug-report-crash.template.md)             |

---

## Severity Definitions

| Level        | Criteria                                | Response Time | Examples                                  |
| ------------ | --------------------------------------- | ------------- | ----------------------------------------- |
| **Critical** | System down, data loss, security breach | < 4 hours     | Login broken, payment fails, data exposed |
| **High**     | Major feature broken, no workaround     | < 24 hours    | Search not working, checkout fails        |
| **Medium**   | Feature partial, workaround exists      | < 1 week      | Filter missing option, slow load          |
| **Low**      | Cosmetic, rare edge case                | Next release  | Typo, minor alignment, rare crash         |

---

## Priority vs Severity Matrix

|               | Low Impact | Medium Impact | High Impact | Critical Impact |
| ------------- | ---------- | ------------- | ----------- | --------------- |
| **Rare**      | P3         | P3            | P2          | P1              |
| **Sometimes** | P3         | P2            | P1          | P0              |
| **Often**     | P2         | P1            | P0          | P0              |
| **Always**    | P2         | P1            | P0          | P0              |

---

## Bug Title Best Practices

**Good Titles:**

- "[Login] Password reset email not sent for valid email addresses"
- "[Checkout] Cart total shows $0 when discount code applied twice"
- "[Dashboard] Page crashes when loading more than 1000 records"

**Bad Titles:**

- "Bug in login" (too vague)
- "It doesn't work" (no context)
- "Please fix ASAP!!!" (emotional, no information)
- "Minor issue" (unclear what the issue is)

---

## Bug Report Checklist

Before submitting:

- [ ] Title is specific and descriptive
- [ ] Steps can be reproduced by someone else
- [ ] Expected vs actual clearly stated
- [ ] Environment details complete
- [ ] Screenshots/evidence attached
- [ ] Severity/priority assigned
- [ ] Checked for duplicates
- [ ] Related items linked
