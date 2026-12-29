---
name: order-after-flow
description: What comes after flow types - LXR-style cycle detection in T2's memory, then Chalk's front end to parity with B::SoN's graph
type: project
---

perigrin, 2026-12-29: after the flow analysis, LXR-style cycle detection, to see if it cuts
the gigabytes a self-compile needs (4.4 GB). Then Chalk's front end, to parity with
B::SoN's IR graph.

**Why:** T2's own graph is cyclic (a node lists its inputs and its consumers), so counting
never frees it. How much of the peak is dead cycles is not measured.
**How to apply:** count that first. Cycle detection frees only what is dead.
