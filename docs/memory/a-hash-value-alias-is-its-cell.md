---
name: a-hash-value-alias-is-its-cell
description: "f8-alias trt001-005: chalk's alias of an existing value in a plain hash is now its cell (Elv kind 4: hash + cell, t2_elv_h), which outlives a delete; a plain foreach binds each item (t2_alias_bind) and stops where one was freed before its turn, as perl dies; map/grep, hslice, a flattened hash and a reversed foreach stay refused"
metadata:
  type: feedback
---

Supersedes the refusal in chalks-hash-alias-is-the-entry.md for a plain
(not reversed) foreach over `values %h` or a hash element. Chalk's t2_elv_h
gives kind 4 (the hash beside the value's cell, the hash made one of cells)
where the key exists in a default or cells hash; else the entry, as before.
B::SoN: `_body_may_delete` no longer refuses `values`/the hash in a plain
foreach, `_refuse_moved_handed_on(hash_cells => 1)` lets a hash element by,
and the `my` iterator over `values` alone is its element whatever the body
frees.

**Why:** perl's foreach holds only the current item (pp_iter's refcount): a
later item the body deletes is freed, and perl dies "Use of freed value in
iteration" (or worse: map and grep read garbage, grep can segfault). A cell
alone would print the old value there -- a silent wrong answer. So the loop
binds each item where its pass begins (alias_bind on the `Count(list) > i`
test) and stops when the cell is no longer the hash's.

**How to apply:** a hash flattened in a foreach is a copy (t2_hpairs)
remade where read, not an alias list: it stays refused when the body may
delete. Map and grep have no bind point: refused. Before relaxing a "may
free" refusal, ask what perl does to the items not yet reached.
