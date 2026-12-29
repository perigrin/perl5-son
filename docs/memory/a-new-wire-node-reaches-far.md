---
name: a-new-wire-node-reaches-far
description: ScopeDrop had to be left out of context counting, needed a corpus fixture, and gave a late read no way out to die by
type: project
---
A node on the control chain becomes "the next statement" for every pass that asks for
one. T2 made a read of $! due there and refused it, as no Exc hangs on a ScopeDrop.
Consumers of a node hold its chain successor and its Exc too.

**How to apply:** for a new node: T2's context counting, component(), the C wire
writer, the deparser, a t/corpus fixture, and every "statement after" lookup.
