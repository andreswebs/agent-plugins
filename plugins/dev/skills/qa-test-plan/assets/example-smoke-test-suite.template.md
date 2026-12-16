# Smoke Test Suite: E-commerce Platform v2.5.0

## Execution Order

| #   | Test ID   | Test Case                             | Priority | Status |
| --- | --------- | ------------------------------------- | -------- | ------ |
| 1   | SMOKE-001 | Homepage loads without errors         | P0       |        |
| 2   | SMOKE-002 | User can login with valid credentials | P0       |        |
| 3   | SMOKE-003 | Product search returns results        | P0       |        |
| 4   | SMOKE-004 | Add item to cart                      | P0       |        |
| 5   | SMOKE-005 | Checkout page loads with cart items   | P0       |        |
| 6   | SMOKE-006 | Payment gateway responds              | P0       |        |
| 7   | SMOKE-007 | Order confirmation page displays      | P1       |        |
| 8   | SMOKE-008 | User can logout                       | P1       |        |

## Pass/Fail Criteria

- **PASS:** All P0 tests pass
- **FAIL:** Any P0 test fails → stop, report blocker
- **CONDITIONAL:** P1 failures with documented workarounds
