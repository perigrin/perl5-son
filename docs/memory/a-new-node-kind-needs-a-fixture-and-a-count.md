---
name: a-new-node-kind-needs-a-fixture-and-a-count
description: "A new wire node (f8-b's Copy, ReadOnly) fails two producer gates and two chalk tests until listed: t/ir-value-split.t's count and list, t/op-coverage.t's corpus fixture, chalk's ir-subclass-field-audit.t %SPEC and llvm-every-son-op-loads.t; chalk's Runtime.pm is one single-quoted string"
metadata:
  type: feedback
---

f8-b added `Copy` (audit 8 R19) and `ReadOnly` (R3) to the wire. The
targeted runs passed; the full producer suite then failed in
t/ir-value-split.t (a hard-coded node count, 109, and a list) and
t/op-coverage.t (no t/corpus/*.pl produced the node). Chalk failed
t/bootstrap/ir-subclass-field-audit.t (every node class needs a %SPEC) and
llvm-every-son-op-loads.t wants a case.

**Why:** these gates enumerate node classes by directory listing, so any
new class trips them; a probe-only test run never touches them.

**How to apply:** with a new node, in the same commit: producer
lib/SoN/IR/Node/X.pm, NodeFactory list, Deparse (VALUE_CONSUMER and a
render arm), TypeLibrary, Serialize/JSON (fields), t/ir-value-split.t,
a t/corpus/*.pl that emits it (t/corpus/aliased_values.pl); chalk
lib/Chalk/IR/Node/X.pm, NodeFactory, Serialize/JSON (both directions),
Builder type_of/_value, ir-subclass-field-audit.t, llvm-every-son-op-loads.t.
A comment added to chalk's lib/Chalk/Target/LLVM/Runtime.pm must write
`perl\'s`: the runtime is one single-quoted Perl string.
