---
name: testing
description: Write and run tests for a change. Use when adding a feature, fixing a bug or before claiming work is done.
---

# Testing

- Use the project's test framework, layout and naming.
- For a bug, write a test that fails first, then fix it.
- Test behaviour through public interfaces, not implementation details.
- Cover the normal case, the edges and the error paths.
- Keep tests deterministic: no sleeps, real network, wall clock or order dependence.
- Never weaken, skip or delete a test to make it pass.
- Report the exact command and result. If tests were not run, say so.
