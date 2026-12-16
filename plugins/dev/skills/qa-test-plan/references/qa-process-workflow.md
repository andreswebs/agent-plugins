# QA Process Workflow

End-to-end testing phases for a feature or release cycle.

---

## Phase 1: Planning

- [ ] Review requirements and designs
- [ ] Create test plan (scope, strategy, risks)
- [ ] Identify test scenarios and edge cases
- [ ] Estimate effort and timeline
- [ ] Set up test environment
- [ ] Define entry/exit criteria

## Phase 2: Test Design

- [ ] Write test cases using standard templates
- [ ] Review test cases with development team
- [ ] Prepare test data and accounts
- [ ] Build or update regression suite
- [ ] Get Figma design access (for UI testing)

## Phase 3: Execution

- [ ] Verify entry criteria met before starting
- [ ] Execute test cases in priority order (P0 → P1 → P2 → P3)
- [ ] Log bugs with clear reproduction steps
- [ ] Validate UI against Figma designs
- [ ] Track test progress and update status
- [ ] Communicate blockers immediately

## Phase 4: Reporting

- [ ] Compile test execution results
- [ ] Analyze coverage gaps
- [ ] Document open risks
- [ ] Provide go/no-go recommendation
- [ ] Archive test artifacts (reports, evidence, logs)

---

## Phase Dependencies

```
Planning → Test Design → Execution → Reporting
                ↑                        |
                └── Retest cycle ←───────┘
```

- **Planning** produces the test plan and scope
- **Test Design** produces test cases and test data
- **Execution** produces test results and bug reports
- **Reporting** produces the go/no-go recommendation
- Failed test cases trigger a **retest cycle** after bug fixes
