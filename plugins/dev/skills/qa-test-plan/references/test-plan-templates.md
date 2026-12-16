# Test Plan Templates

Standard templates for creating comprehensive test plans.

---

## Templates

| Template              | File                                                                                    |
| --------------------- | --------------------------------------------------------------------------------------- |
| Standard Test Plan    | [assets/test-plan-standard.template.md](../assets/test-plan-standard.template.md)       |
| Lightweight Test Plan | [assets/test-plan-lightweight.template.md](../assets/test-plan-lightweight.template.md) |

---

## Test Plan Sections Reference

### Test Scope Guidance

**In Scope** should cover:

- All new functionality being delivered
- Affected existing functionality (regression areas)
- Supported platforms, browsers, and devices
- Integration points with other systems
- Data migration or conversion (if applicable)

**Out of Scope** should clarify:

- Features not changing in this release
- Third-party systems tested independently
- Performance/load testing (if handled separately)
- Automated test coverage (if separate effort)

### Risk Assessment Categories

| Category  | Examples                                                 |
| --------- | -------------------------------------------------------- |
| Technical | New technology, complex integration, incomplete APIs     |
| Resource  | Staff availability, skill gaps, shared environments      |
| Schedule  | Compressed timeline, dependencies on other teams         |
| Quality   | Incomplete requirements, changing scope, unstable builds |
| External  | Third-party dependencies, regulatory requirements        |

### Entry/Exit Criteria Examples

**Entry Criteria:**

- Requirements reviewed and approved
- Test environment provisioned and verified
- Test data created and loaded
- Build deployed and smoke tested
- Access credentials distributed

**Exit Criteria:**

- 100% P0 test cases executed and passed
- 95% P1 test cases executed, 90% passed
- All critical and high bugs fixed and verified
- Performance benchmarks met
- Stakeholder sign-off received
