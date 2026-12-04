---
name: a-list-with-no-context-is-the-caller-s-list
description: "Audit 7 V1 V3 V6 V9 (branch f7-a): a return list's items carry no context (want 0), so the lists rule that asked for list context (want 3) never saw them; `\\@a` was not a reference for ModSets; `s///r` is its target where nothing matches (EffectTable::subst_r_target); a list assignment as an argument refused where its values cannot be lined up; `$x++` after `local` typed by the name's old stamp"
metadata:
  type: project
---

Branch `f7-a` (2026-12-04), producer from c50ff41f, chalk 0281d9e7.
Audit 7 (docs/research/2026-12-04-memory-model-final-audit-7.md, 4.3, 4.5, 4.7).
probes/t: V1 19 REFUSED, V3 5 REFUSED, V6 26 REFUSED, V9 2 SAME (lowered).
Whole t/ sweep: SAME 1372 REFUSED 843 LOUD 19 WRONG 65 (the other classes).

| class | root | fix |
|---|---|---|
| V1 | `_reread_exit_operands` already asked the lists rule of a `return` list and a sub's last list, but `_alias_list_sources` took an aggregate only at want 3; perl leaves a return list's items at want 0 (the caller decides) | want 0 counts as a list |
| V1 (tn29) | `_address_taken` marks scalars only, so `ModSets::_referenced` said a `my @a` handed on as `c(\@a)` was reached by no reference: conflict none. Wrong in a plain list too | `_referenced` adds pad arrays/hashes under `srefgen`/`refgen` |
| V6 | `subst` in `%NEW_VALUE` for every flag | `EffectTable::subst_r_target`: with PMf_NONDESTRUCT the op hands on its target (new only if the target is); `_sv_may_be_stored` and `ModSets::_target_effects` follow it |
| V3 | args lined up with ops only when counts match; a list assignment pushes several, so each value went through `_alias_place` and a `my` target bound to a read of `$x` became `$x`'s place | refused beside another argument where its right side reads a scalar a store here may change, or with a callee storing through @_ / unknown |
| V9 | the post-increment's `// 0` is skipped for an Int stamp; the fresh read hash-conses to the read the walk typed Int before `local($x)` | `_last_write_is_local`: the stamp is not trusted when the name's last write on the chain is its `local` |

**Lessons.**
- An op's context bits are 0 inside a `return` list and a sub's last
  statement. A rule keyed on `== 3` (list) silently skips them; ask `!= 1 && != 2`.
- A stamp copied onto a fresh read does not survive hash-consing: `make`
  returned the old node with the old stamp. Decide the type from the chain,
  not from a stamp you pass in.
- The scratchpad is shared with other agents: a file named `runp.pl` was
  overwritten under me (it ran another worktree's probes). Use a
  subdirectory of your own.
- `prove` without `-l` loads the installed SoN and prints "No plan found".
- Refused by choice, SAME before (19): tf01 tf03-tf07 tf09-tf15 tf17 tf18
  tf20 (an `s///r` that does match, beside a store to its target: right
  only because it matched; lowering needs "did it match" on the wire),
  tn69 tn76 to28 (a swap as an argument, right only because the swapped
  variables were themselves places).
- Not done: lowering V6 (a ternary on a match of the same pattern) and V3
  (one place per target).
