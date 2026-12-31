---
name: the-cheap-suite-goes-first
description: "validate T2 changes in this order: T2 suite, then self-compile; ask what a reference is of, not its type"
type: feedback
---
**Order.** Stage 9 ran the self-compile (78 min) and the probes (2 h) before the T2 suite (40 min). Each of three
regressions the suite would have shown in half an hour restarted both. On a changed T2: its suite first, the
self-compile once, at the end, on the commit to be pushed. `tools/build-impl-runtime.pl` before either (Impl.ll).

**A lost SAME is not a WRONG.** The probe run printed no WRONG and still held two programs that pu accepts and the
new code refused (`grep "REFUSED  (was SAME)"`).

**A better type may be a wider one.** `bless \%h, $c` is a reference to a hash *or an object*: `Ref`. T2 asked
`stamp_is('HashRef')` where it meant "is it made of a hash": `Ref->is_to_container` asks what it is of.
