---
name: implementation-quality
description: Use when implementing or validating code for correctness, maintainability, security, and regression resistance.
---

# Implementation Quality

- Follow existing language, framework, formatting, and testing conventions.
- Keep changes focused and avoid unrelated refactoring.
- Handle invalid input, errors, resource cleanup, and boundary conditions.
- Protect secrets and sensitive data; validate trust boundaries.
- Add or update tests for behavior changed, including relevant edge cases.
- Prefer deterministic tests and meaningful assertions.
- Run targeted checks first, then broader checks when proportionate.
- Inspect the final diff for accidental changes and scope creep.
- Report checks accurately; never imply an unrun check passed.
