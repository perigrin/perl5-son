---
name: a-magic-lvalue-alias-keeps-its-state
description: "f8-alias trb804: substr/$#a as a foreach/map/grep item is an Lvalue place (V17); chalk must make its PVLV once per node (memo), hold $_ as the raw alias, make a my iterator its element; a my array assigned whole is an SSA rebind, refused by name"
metadata:
  type: feedback
---

`$_ .= "!" for (substr($x, 0, 1) = "z")` was refused by name ("the wire has
no such place"). Lowered now: an `Lvalue` place (kind substr [var, off, len]
or arylen [array]), chalk Elv kinds 2 and 3 over t2_lvread/t2_lvwrite and
AvFILL/av_fill. See docs/research/2026-12-06-a-magic-lvalue-place.md.

**Why:** each silent wrong answer found on the way came from treating the
PVLV as a value:

- chalk rebuilt the alias list per store target, a new PVLV each time: the
  length a store moved was lost by the next store. Memoize per node.
- a copy of `$_` in main::_ is stale once the target changes: force
  topic_alias when an Lvalue exists and the program reads `$_`.
- a `my` iterator read where bound is stale: mark it address-taken, so it is
  its element and read where it is read.
- `@a = ()` / `undef @a` of a `my` array rebinds it in SSA (no store), so
  `$#a`'s alias names the old array: refused by name inside the loop.
- `$#a` written (OPf_MOD, not only OPf_REF) mutates the array: note it.

**How to apply:** for any alias that is not a plain SV (a PVLV, an entry),
test two stores through it, a body that changes the target, and a sub that
reads `$_`; these are where a copy hides.
