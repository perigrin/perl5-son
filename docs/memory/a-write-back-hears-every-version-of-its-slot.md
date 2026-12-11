---
name: a-write-back-hears-every-version-of-its-slot
description: "Audit 14 X1-X3 and LOUD fixed (audit-14, 2026-12-11): a demoted foreach copy's item is stored by _place on EVERY version of its slot (an Assign, a 4-arg/lvalue substr, s///, tr in either walker), hooked for every demoted copy, not only one the body rebinds; a counting tr is no write; an arm's merge Phi is no store (the LOUD seven); ModSets took substr's pushmark for its string (4-arg/lvalue substr stored nothing: EffectTable::replaces_first); `$alias_ok` asked rebinding writes only (kf132); a match named its iterator by targ and read the slot (kf151); chalk built a foreach/map list again for a call's argument (X2: list_read_array, one array); a field item is a place"
metadata:
  type: project
---

Branch audit-14 (producer), audit-14-c (chalk: the 63 kf rows).

| class | was | now |
|---|---|---|
| X1 substr, X3 s/// in an arm | the copy's write-back hooks (`ON_DEFINE`, `%ON_SLOT_STORE`) were installed only under `$at_write`, i.e. when `$writes_iter` -- and for a demoted slot `_body_writes` counts only ops that REBIND it (`_demoted_rebinds`); a substr or an arm's s/// stores the slot and binds nothing: no hook at all. `_place` heard only `Assign [PadAccess slot, v]` | `%ON_SLOT_STORE` set for every demoted copy; `_place` stores the item on any version whose first operand is the slot (an Assign: its value; else the slot read after it). One rule, every walker, every in-place op, the unprobed ones too. A counting tr (stores nothing, EffectTable::bound_target) masks the hook |
| kf132 `substr(...) for 1` | the outer iterator was aliased by reference (`$alias_ok` saw no write: `$writes_iter` again) while the substr wrote the pad slot no one read | `_body_writes(..., $stores = 1)`: any write of the iterator refuses the reference |
| kf117 `do { $x }` + substr | ModSets `_target_effects` took `substr`'s first kid -- the ex-pushmark -- so an lvalue or 4-arg substr stored nothing; the "(scope)" refusal missed it | first real kid (REPL_FIRST: the second); `EffectTable::replaces_first($op)` is the fact, used by ModSets `_stores` and the walk. kf117 REFUSED by name, as s/// and .= over `do { $x }` were |
| X2 a sub writing `$_[0]` of the iterator | chalk's argument took the element from `alias_list` -- a second array built from the list -- while the body read `list_read_array` (verified in the LLVM: `%v2` read, `%v14` written) | an element of an unnamed static list or a slice is the element of `list_read_array` (one list, one array); a bare Slice (a map's list) reads through its aliases, as perl's map makes and aliases each |
| X2 kf151 `g($e) if $e =~ /a/` | the match names `$e` by its targ (no padsv) and read the demoted slot, which under a by-reference alias nothing stores | `_iter_alias_read`, shared by padsv and the match |
| X2 a field | the list held the field's value; the argument its cell | a scalar field item is a place (`_alias_list_items`); the iterator stays a copy (`_list_of_temporaries` ignores a field place) whose item store writes the field through its alias |
| X2 follow-on (sweep: kf058, kf164, kf312, vvt16-18 went REFUSED -> WRONG) | taking the argument's element from `list_read_array` dropped `alias_list`'s refusals: that path turns strictness off, so `reverse @a`, `@a[0,1]` and `(@a, @b)` of arrays read at no version were copied | `list_read_array($c, 1)` from `arg_alias` keeps them: a folded array, or a list a builtin made (not a scalar call such as `lc`, not `values`, not a plain sub's), is refused by name as before |
| an s/// in an arm on an iterator demoted beside a call, over `$xs->@*` (chalk lib's `EmitHelpers::_repair_stale_merge` shape; t/loop-body-is-walked-once.t) | translated; perl's `z b` came out `a b` (deparser and chalk both) | REFUSED by name ("a loop body writes its iterator ... where its ops do not show it"): `$writes_slot` takes the reference alias away, and the walk then sees the write the rebinding scan missed. Not lowered: a sub of chalk's own lib with this shape is refused now, where it was silently wrong |
| gate: chalk corpus curly/dijkstra.pl SAME -> REFUSED (kf318, kf319) | `$writes_slot` read `printf "%s", $v` as a write of `$v`: `_op_writes_key` kept its own list of "flagged OPf_MOD, only read" ops, with sprintf and without prtf. The alias was refused and the demoted iterator over `sort keys` met the call-list refusal. Under the alias, the padsv handler's forward scan took a printf operand followed by `$far{$s}` for a store and read the bare slot (`=1` for `A=1`, a silent WRONG already at base without a handle) | one fact, `EffectTable::reads_its_operands`, read by `_op_writes_key`, `_iterator_may_be_written`, and the padsv handler by the op's consumer in the tree (`_operand_consumer`), not only the next op |
| LOUD 7 | `$store_at_write` stored an arm's merge Phi into the item every pass, a literal's too | a merge Phi (not a Loop's) is no store: each way in stored its write |

**Lessons.**
- A hook's install condition is a second event filter: X1/X3 were not
  "_place hears only Assign" alone -- the hook was never installed, because
  "written" meant "rebound". Grep every `$writes_iter`: three decisions
  (hooks, `$alias_ok`, ...) asked the rebinding question for "is it written".
- A fact table that reads the first kid of a LISTOP reads its pushmark.
- A fix that makes a write land can turn a silent WRONG into a LOUD (kf117:
  the copy was a folded literal): run the fixed probes before the sweep.
- Re-routing a value through a shared helper also re-routes its refusals:
  the helper that reads (non-strict) is not the one that may be written
  through. Diff the sweep's REFUSED -> WRONG rows, not only WRONG -> SAME.
- A new consumer of an old scan inherits its false positives: `_op_writes_key`
  was only ever asked "rebound?" of a demoted slot, where a printf operand
  never counted. Before adding a caller, grep for the facts the scan copies
  (`OPf_MOD but only read`) and make it read the one table.
- Ask "who consumes this operand" by the tree (the parent), not by the next
  op in exec order: the next op may be another operand's own.
- Verify a chalk root from the IR, not the code path: the X2 report's reading
  was right for calls and wrong for the field (the list was a copy of the
  field, not the field), and missed kf151 (producer) entirely.

Related: [[an-in-place-op-is-no-value-its-variable-read-after-it-is]], [[the-fourteenth-final-audit-s-wrong-answers]].
