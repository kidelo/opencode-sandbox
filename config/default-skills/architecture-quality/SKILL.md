---
name: architecture-quality
description: Use when evaluating system design, module boundaries, dependencies, APIs, or architectural changes.
---

# Architecture Quality

Evaluate architecture in the context of the existing system:
- responsibility boundaries, cohesion, and coupling;
- dependency direction and interface stability;
- data ownership and lifecycle;
- error and failure handling;
- security and trust boundaries;
- observability and operational burden where relevant;
- compatibility, migration, rollout, and rollback;
- complexity introduced versus concrete value.

Prefer established repository conventions and incremental evolution. Do not optimize for hypothetical future requirements. Record consequential decisions as ADRs; skip trivial decisions.
