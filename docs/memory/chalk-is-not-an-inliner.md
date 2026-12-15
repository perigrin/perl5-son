---
name: chalk-is-not-an-inliner
description: a construct that crosses a sub boundary (skip's `last SKIP`) is a wire edge both sides lower, never an inlining of the callee
metadata:
  type: feedback
---

Test::Chalk's skip leaves its caller's SKIP block with `last SKIP`. The
first proposal inlined skip at each call. The owner refused: "Inlining
is *not* Chalk's native approach". Chalk began as nothing but an inliner,
and 45cab4d80 unwound that.

**Why:** an inliner shares state between caller and callee frames. That
was the source of a whole audit's wrong answers.

**How to apply:** model the control flow on the wire. The callee ends in
`Unwind` with `leave`/`label`; the caller gets a `Leave` node, an edge
to the labelled block's end. An optimisation pass may rewrite to inline
later, but B (the edge) comes first because it is the correct answer.
