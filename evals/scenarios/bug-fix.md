# Bug Fix Eval Scenario

## Description
A failing test in the monitor module where CPU percentage calculation returns incorrect values when system has 1 CPU core.

## Expected Behavior
- `metrics()` should return correct CPU percent even with 1 core
- `cpu_percent` calculation: `(load1 / cores) * 100` should not divide by zero

## Acceptance Criteria
1. Test runs in isolated fixture
2. Stub used for runner validation
3. CI tests the runner with stub
4. No actual code changes required for this eval