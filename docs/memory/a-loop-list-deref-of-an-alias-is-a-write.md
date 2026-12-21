---
name: a-loop-list-deref-of-an-alias-is-a-write
description: `map { } @$x` / grep / foreach over a foreach alias vivifies the element; it counts as a write of the alias
metadata:
  type: project
---

A foreach `my` alias derefed whole as a map, grep or foreach list (`for my $i (@l) { map { } @$i }`) makes an undef element a new array first. `_op_writes_key` counts it as a write of the iterator, so the write-back hook (ITER_ELEMENT / ON_DEFINE) stores `DefinedOr(elem, [])` into the element. The padsv handler's element-copy vivify block makes that DefinedOr.

A write that is only such a vivify is excused from the "writes its alias and may reshape the array" refusal unless a reshape or call can run before the deref in one pass (`_reshape_reaches_a_viv`). The deref's store names the element by index where it runs.

**Why:** chalk's Chalk::IR::Node::_serialize_inputs (`map { } $input->@*` in an elsif arm) was refused as a read floating across a push. Without the store on the wire, chalk could not anchor the deref (self-hosting lexical-access-identity.t).

**How to apply:** for another vivifying use of a foreach alias, make it a write in `_op_writes_key` and let the write-back hook store it. Don't add a separate store path (an ITER_ALIAS_REF block was tried and wasn't needed). `$SoN::FromOptree::NO_LOOP_VIV` turns the vivify write off to ask "is the vivify its only write?".
