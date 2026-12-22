---
name: an-lvalue-ternary-a-loop-aliases-is-a-place-select
description: A ?: under foreach/map/grep (OPf_MOD) whose arm stores an element is a place-select -- a TernaryExpr, stamped List, of each arm's places; scoped to element-store arms so other control-flow ternaries keep their Phi
metadata:
  type: project
---
`for (C ? @a : $a[0])`, `grep {...} C ? $r->[0]->@* : $e` -- perl hands on the
ALIASES of the arm taken, and that arm alone makes its element / vivifies its
deref. B::SoN lowers it as a TernaryExpr (stamp List) of places; chalk's
alias_list already builds each arm in its own block.

**Why:** chalk's WireReads.pm:107 (self-host ratchet, owner chose "Place-select").
A first cut applied it to every MOD ternary under a loop; census case 211
(`$e ? @{ $r->{s} // [] } : ()`, an arm with its own inner region) lost: its
arm value hangs off a Phi inside the producer's If, unreachable from chalk's
re-branch. Scoped to `$elem_branch` it keeps the old Phi merge.

**How to apply:** pieces that must move together -- the merge (no arm values
pushed, so no orphan Phi), the List stamp (a scalar arm is one item; Unknown
counted the ternary as one), _alias_list_items keeping the stamp and noting
literal mutation, _place_vivifying_list looking into ternary arms, grep's
one-aggregate shortcut not swallowing a ternary with a non-aggregate arm,
_sv_may_be_stored reading a cond_expr's arms (a push stores no scalar).
