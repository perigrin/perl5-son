---
name: four-self-host-decisions
description: Owner's rulings (2026-12-17) on state, caller context, grep's list and module file-level code
metadata:
  type: project
---
The four self-hosting blockers are decided. Don't re-ask.

1. **`state`** is a `my` without re-initialization on scope entry: a location
   that lives across calls (like a file lexical) plus a once-flag on its
   initializer. "Very very easy in SSA."
2. **Caller context** is threaded through. A call in a sub's returned position
   runs in the sub's caller's context. The wire says so and chalk passes the run-time
   context to the callee. Don't derive the scalar face from the list face.
3. **Grep/map/foreach over an array, past calls the producer can't see into:**
   take the list once when the walk starts, as perl's stack does, and walk that copy.
4. **A followed module's file-level code** (AuditProbe's `my $LLI = ...->path`)
   is accepted by the producer. It runs once at start-up, so GCM places its nodes
   at the top of the graph. Don't move it into the subs.

**Why:** the owner ruled on each (2026-12-17) after they blocked most of chalk's t/.

**How to apply:** build to these shapes. Item 2 changes the wire, so show the
owner the wire shape before building it.
