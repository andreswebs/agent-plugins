# Test Case Templates

Standard templates for creating consistent, comprehensive test cases.

---

## Templates

| Template              | File                                                                                    |
| --------------------- | --------------------------------------------------------------------------------------- |
| Standard Test Case    | [assets/test-case-standard.template.md](../assets/test-case-standard.template.md)       |
| Functional Test Case  | [assets/test-case-functional.template.md](../assets/test-case-functional.template.md)   |
| UI/Visual Test Case   | [assets/test-case-ui-visual.template.md](../assets/test-case-ui-visual.template.md)     |
| Integration Test Case | [assets/test-case-integration.template.md](../assets/test-case-integration.template.md) |
| Regression Test Case  | [assets/test-case-regression.template.md](../assets/test-case-regression.template.md)   |
| Security Test Case    | [assets/test-case-security.template.md](../assets/test-case-security.template.md)       |
| Performance Test Case | [assets/test-case-performance.template.md](../assets/test-case-performance.template.md) |

---

## Quick Reference: Test Case Naming

| Type        | Prefix   | Example     |
| ----------- | -------- | ----------- |
| Functional  | TC-FUNC- | TC-FUNC-001 |
| UI/Visual   | TC-UI-   | TC-UI-045   |
| Integration | TC-INT-  | TC-INT-012  |
| Regression  | TC-REG-  | TC-REG-089  |
| Security    | TC-SEC-  | TC-SEC-005  |
| Performance | TC-PERF- | TC-PERF-023 |
| API         | TC-API-  | TC-API-067  |
| Smoke       | SMOKE-   | SMOKE-001   |

---

## Priority Definitions

| Priority | Description                        | When to Run    |
| -------- | ---------------------------------- | -------------- |
| P0       | Critical path, blocks release      | Every build    |
| P1       | Major features, high impact        | Daily/Weekly   |
| P2       | Standard features, moderate impact | Weekly/Release |
| P3       | Minor features, low impact         | Release only   |
