---
name: fixture
description: Scaffold a negative fixture for a checker, so check_negative_fixtures.sh stays green.
disable-model-invocation: true
argument-hint: "<scripts/check_*.py>"
---
1. Read scripts/check_negative_fixtures.sh and two existing fixtures to learn the convention
   (location, naming, how the expected failure is asserted). Follow it exactly. Don't invent one.
2. Write the smallest input that the named checker must reject, with a comment saying which rule.
3. Run `python3 <checker> --self-test`, `./scripts/check_negative_fixtures.sh` and
   `./scripts/self-tests.sh`. All must pass, and the fixture must fail the checker for the stated reason.
