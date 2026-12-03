---
name: a-table-row-is-not-a-handler
description: Audit-6 fix round (U2 U8 U10 U12 U20): an op-map row with no handler is refused by rule; measure what reaches a fallback before closing it
metadata:
  type: reference
---

Sixth final audit fix round, producer side, classes U2, U8, U10, U12, U20.

**A row in OpMap is not a handler.** `cmpchain_dup`/`cmpchain_and` had rows
(`undef` node type) and nothing built them: the generic tail refused only the
ops `%UNBUILT_OP_GAP` listed, the main walk stepped past any branch op no case
took, and an unknown op was skipped with a warning. All three are now GAPs by
rule (62c8936f). `CORE::dump()` was another silent row.

**Measure a fallback before closing it.** A temporary `$ENV{PROBE_OPS}` line
at each fallback, appending the op name to a file, then all 2337 probes
through the producer alone (xargs; a probe exiting 255 aborts xargs -- end the
sh -c with `; true`) and `prove -lr t`: only cmpchain reached them. The
"structural ops pass through here" comment was stale. `_walk_branch`'s
'unhandled' stop is used on purpose (iter, flip, flop, once, range).

**OPf_MOD on a call argument is not "want the aggregate".** pp_rv2av hands on
the array only for OPf_REF or OPpMAYBE_LVSUB; every entersub argument carries
OPf_MOD, so `g(scalar(@$x))` passed the reference (U10).

**A list-context match is counted by its groups.** `$#+` after `"" =~
/(?:PAT)|/` is perl's own count (refuse a code block first, it would run);
`_capture_group_count` overcounts and is only safe for reading groups (U8).

**An in-place sort/reverse leaves the folded list's pushmark** live; the
enclosing block drops it. The walk did not, so a `join` around a `do` holding
`@x = reverse @x` popped to it (U20).

**`?:` and `$$r` arguments are values, not places** -- except a ?: whose arms
are spelled as their (address-taken pad) variables, which passes them by alias
to a store through @_. Checked against the callee's own MOD set without its
'P' effects (U12); a callee ModSets cannot name passes only a `my` no
reference, closure or named sub reaches. Keep `$$r` in the lists rule's places:
taking it out sent 17 SAME probes (`f($$r, c())`) to REFUSED -- rerun the SAME
probes after any narrowing, not just the class.

**An effect arm's value is a Phi at the join** (e877b01c). The value `and`
built And(lhs, arm value) on the merged path unless the arm pinned a read, so
`$c && t(2) < 3` handed chalk a tree over the call and t ran twice. As a Phi
the arm is a block, and perl scopes `$1` to it: carry the captures out
(`_pin_arm_captures`, shared with `_short_circuit_as_branch`). A grep-by-name
subset of t/ (and|or|arm|value) missed that regression; another subset
(share|capture|match) caught it -- run the full suite after a shared-path change.

**A rule on the node beats a flag at each site** (U11): `shared` was set by
hand at ~30 PadAccess builders and one (the s///r subject) forgot it. Set in
PadAccess's ADJUST from `$SoN::FromOptree::SHARED_SLOTS`.

**"Never other than its kind" is only true of its kind** (U18): a fresh
[...] read as `%` always dies, yet `_through_ref_container` exempted every
literal, so the deref was unpinned and an unused one fell out of the eval.
Deparse does not render an unused pinned read, so its round trip cannot show
the fix: test the wire (control_in plus an Exc edge).
