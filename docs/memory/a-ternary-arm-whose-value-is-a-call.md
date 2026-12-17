---
name: a-ternary-arm-whose-value-is-a-call
description: "A consumed ?: arm that stores an element (a vivified call argument, an element the call writes) and yields a call that is the arm's last memory effect is merged as the call's value, not refused: the value is made where the call ran, after the store."
metadata:
  type: project
---

Found compiling chalk's lib/ (2026-12-17, self-host ratchet):
Chalk::Regex::Graph::if_ has `$state{var}{$v} = $t == $e ? $t : $self->node(...,
stamp => $state{stamp}{$v})`. The argument vivifies `$state{stamp}`, an element
store, so the arm was refused as "a consumed ternary arm stores an element and
yields a value that is not a constant".

**Why:** that rule guards a merged value spelled at the join that would
re-read memory after the arm's store. A call that is the arm's LAST memory
version (`$val == $asim->memory`) is pinned; its value is made where it runs,
after the store, and nothing runs between it and the join. perl's leavesub
copies a plain sub's return, and chalk keeps that copy (probe: `sub g {
$_[0] } my $x = g($a[0]); $a[0] = 5` prints 1).

**How to apply:** _handle_cond_expr skips the arm in both checks (the
not-a-constant check and the re-read/last-effect check) when the arm's
value is a Call equal to its last memory and WANT is not the caller's (0).
`$c ? inc($a[0]) : 5` (inc writes `$_[0]`) now round-trips instead of being
refused (two deparse tests changed from refuses to round_trips). Tests:
t/deparse-an-element-store-in-a-ternary-arm.t; chalk
t/bootstrap/ir/llvm-a-ternary-arm-whose-value-is-a-call.t. Pinned reads too (2026-12-17, emit_prog `$empty ? $state{nslots}++ : undef`):
the value is the arm's last memory version (a read pinned where it stands,
Regex::Graph::build's `$p->{tree}{items}[0]`), or, for a postincrement, a
value whose cone holds only pinned reads (`_value_reads_no_memory($v, $at,
$pinned)` skips nodes with a control_in): the old value is read before the
store and fixed there. A value equal to the stored value still refuses.
