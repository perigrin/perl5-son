---
name: happy-path-first
description: Until the happy path is complete, do not go looking for more unhappy paths - fix what blocks it, refuse or record the rest
type: feedback
---

perigrin, 2026-12-30: until the happy path is complete, don't go looking for more unhappy paths. (Said of random
tests and probe generators: they hunt for problems for a solution.)

**Why:** 22,408 audit probes grew one bug at a time while flow types, cycle detection and the front end waited.
**How to apply:** the happy path is flow types, cycle detection, then chalk's front end in B::SoN's place. A bug met on
the way that blocks it is fixed; another is refused by name or written down. A silent wrong answer is still never
made on purpose. No new probe sets, audits or generators before then.
