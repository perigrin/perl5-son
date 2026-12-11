---
name: the-fourteenth-final-audit-s-wrong-answers
description: "Fourteenth final goal audit 2026-12-10 (read-only), heads 0c04d3fe / d579b178b: 317 probes (kf*), 63 wrong in 3 classes, all at a `my` foreach/map alias over a list that is not a place (W1's shape): X1 substr 4-arg/lvalue never stores the item (a Call version, not an Assign: %ON_SLOT_STORE misses it); X2 a sub writing $_[N] of an alias by Ref [Subscript [list, i]] misses it (chalk builds the argument's list again, Calls.pm:800/824/918); X3 s/// in an arm (main walker binds nothing, :28031) never stores the item; 7 LOUD: the arm's merge stored into a literal item"
metadata:
  type: project
---

Fourteenth final audit of the memory-model goal (2026-12-10;
docs/research/2026-12-10-memory-model-final-audit-14.md). Producer 0c04d3fe,
chalk d579b178b. No code changed. 317 hand-written probes `kf001`-`kf317`:
SAME 94, REFUSED 153, LOUD 7, **WRONG 63**. Chalk has 245 as rows; the 63
are in probes/kf, 9 whose wires break a verifier rule (L13) in
probes/kf/unverified.

- **W1's ops hold** at statement level in the loop-body walker: `s///`,
  `tr`, `.=`, `x=`, `++`, chop, chomp, `op=`, list assign, `undef` through
  a copied iterator over a call, `values`, a slice, a field.
- **X1 (23)**: `for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q') }` leaves
  %h. The substr is `Call substr [PadAccess $e]` placed as a version
  (FromOptree.pm:16382-16389; lvalue :13394-13426); the copy's write-back
  hears only a bind (ON_DEFINE) or an `Assign [PadAccess targ, v]`
  (`_place`, :964-967). The call-list refusal (:20347) covers only Call
  lists, not a slice, a field, `do { $x }`, `(@a, @b)`.
- **X2 (26)**: `sub g { $_[0] .= '!' } for my $e (f()) { g($e); print $e }`
  prints the old value. Wire: iterator `Ref [Subscript [list, i]]`, arg
  `PostfixDeref [ref]`, read after through the same ref -- sound if the list
  is one array. Chalk swaps the arg to its `alias_element` (Calls.pm:800) and
  takes the element from `alias_list`/`args_array` -- a list made again
  (:824, :918). Also a field, `lc $x`, `"$x"`, map over a call/slice/lc.
- **X3 (14)**: `$e =~ s/./X/ unless ...` (any arm) over `(@a, 'ef')`,
  `(@a, @b)`, a slice, a field: the arm is the main walker's, whose in-place
  s/// binds nothing (:28029-28031); W1's fix changed only the loop-body
  walker's s/// (:22104).
- LOUD 7: an arm writing the alias over `(@a, 'ef')`: the merge's
  `Assign [Subscript, Phi]` is stored every pass, into the literal too
  (chalk: "Modification of a read-only value").

**Lessons.**
- A write-back made of hooks misses every write that is not one of its
  events. After a fix that adds a hook, probe the writes that are neither
  (a builtin's version, an op in an arm walked by the other walker).
- "Both walkers" must mean both for every op in the fix: list each op x
  each walker (loop body, main/arm) and probe each cell.
- A scratch check is not a probe: claims in the report need a numbered
  probe (kf314-kf317 were added for that).

Related: [[the-thirteenth-final-audit-s-wrong-answers]], [[an-in-place-op-is-no-value-its-variable-read-after-it-is]].

Fixed (X1-X3, the LOUD seven): [[a-write-back-hears-every-version-of-its-slot]].
