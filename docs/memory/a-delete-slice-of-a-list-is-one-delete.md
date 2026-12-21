---
name: a-delete-slice-of-a-list-is-one-delete
description: `delete @h{LIST}` in void context with run-time keys is one Delete of kind hash_slice over the hash and the list; the backend loops
metadata:
  type: project
---

`delete @h{@k}` (keys an array, a grep, a call) cannot be unrolled by the walk:
how many removals is known only at run time. The owner's choice (2026-12-21):
ONE Delete, `kind => 'hash_slice'`, inputs [hash, list], one memory step. Chalk
lowers it to t2_hdelete_list (each key removed in order, the list made first).
"We can unroll that as an optimization later if needed."

**Why:** a single-key Delete fed the list deleted one key built from the whole
list (the deparser printed `delete($h{@k})`) -- a silent wrong answer.

**How to apply:** only a hash's slice, in void context, of one list operand.
Its removed values read, an array's slice, or a list mixed with keys stay
refused by name. Anything keyed on `kind eq 'hash'` does not take a
hash_slice for a one-key delete; extend it on purpose when it should.
