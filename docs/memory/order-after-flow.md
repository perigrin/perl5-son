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

perigrin, 2026-12-30: during the parity work, also move out of the `Chalk::Bootstrap`
namespace. It came from a misunderstanding that got away from us.

**Size then:** 22 modules in lib/Chalk/Bootstrap; the name is in 26 files of lib, 174 of t and
9 of script; t/bootstrap holds 1,206 files (T2's tests among them).
**How to apply:** new modules don't go in `Chalk::Bootstrap`. New names are perigrin's to approve.
`Chalk::Scheduler::*` is written by the front end and read only by tests: a candidate to
remove in the same work, not yet approved.

POD (chalk #165): chalk has none, so decide when the front end gets there (perigrin, 2026-12-30).
One candidate: POD as part of the grammar's white space, as comments are.

perigrin, 2026-12-31, the order now: (1) the speed fixes in Chalk's Flow, (2) the two-pass flow
design, in B::SoN first: pass one in B::SoN, pass two as the first step of T1 to T2, (3) parity of
Chalk's own front end with B::SoN's graph. Pass one goes into that front end after its graph has
memory order and captures; the idea is to run it as the Earley sets close.
**How to apply:** the design changes the wire and leaves decisions open: ask before building those.
This order does not name the profile of T2's compile time or the LXR-style cycle detection: ask where they go.

**First step of pass one (owner, 2027-01-01): the join of two types is the union of their two sets.**
Flow's own type does that already. `SoN::MOP::Type::join`, Chalk's copy of it and `son_stamp_join`
(son_stamp.c) climb to the nearest common parent when neither type is below the other: `Int` with
`ArrayRef` gives `Scalar`, where `either` gives `ArrayRef|Int`. A sub's summary made with that join
loses what pass two needs. Change all three together. `either` keeps its limit: more than 8 object
classes are `Object`.
