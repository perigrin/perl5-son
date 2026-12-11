---
name: a-format-a-handler-and-a-comparator-each-say-what-they-store
description: "Audit 15 Y1-Y3 fixed (audit-15, 2026-12-11): a sprintf/printf format with %n refused by name and a format that is no constant pinned (EffectTable::format_stores; the reads_its_operands shortcut retired); the loop-body walker's own s/// handler replaced by _translate_subst (it popped no stacked subject, read no /r value subject), keeping its in-place rebind ($rebind, _demoted_rebinds counts on it: 65 SAME lost without it); a sort comparator that may write $a/$b refused by name (_op_writes_key + calls that may write an argument); _op_writes_key missed `$pkg =~ tr///` (target is tr's elder sibling)"
metadata:
  type: project
---

Branch audit-15 (producer), audit-15-c (chalk: the 46 kg rows).

| class | was | now |
|---|---|---|
| Y1 `sprintf("abc%n", $x)` dead | `%PURE` lists sprintf; a pure Call nobody reads is not in the graph, so chalk's `%n` refusal (only where it emits) never ran | a constant format (folded from a `my` too) holding `%n` (`EffectTable::format_stores`: `%%` is a percent, `%ln`, `%2$n` count) is refused by name in B::SoN, sprintf and printf; a format that is no constant is pinned, so chalk refuses "a format made at run time" by name. 21 WRONG -> REFUSED |
| Y2 `print $@ =~ s/\n//r` in a loop | the loop-body walker carried its own s/// handler: no pop of a stacked subject (package scalar, `$@`, `our` iterator), no `$r_value_ok` for `(my $t = $s) =~ s///r` | the loop body calls `_translate_subst`, as the main and arm walkers do; void pops its value. tr///r and y///r were already one path (`_step`). 16 WRONG -> SAME |
| Y2 follow-on (first sweep: 65 SAME -> REFUSED, "a demoted foreach iterator its ops show rebound, and the walk did not") | the old loop handler rebound an in-place subject to `_slot_now`; `_translate_subst` does not (main walker: memory carries it) and `_demoted_rebinds` says a pass's s/// rebinds | `_translate_subst(..., $rebind = 1)` from the loop body: the same rebind, one handler |
| Y3 `sort { $a .= '.'; $a cmp $b }` | perl aliases `$a`/`$b` to the elements; the comparator graph stored the package `$a`, chalk sorts copies | refused by name in `_sort_comparator_name` (block and named sub) when any op may write `$a`/`$b` (`_op_writes_key`, audit 14's notion) or hands one to a call that may write an argument. 9 WRONG -> REFUSED; kf271 (`$a =~ s/z/Z/` that never matches) SAME -> REFUSED, honestly: it may write |
| `$pkg =~ tr///` | `_op_writes_key` climbed past the stacked null: tr's target is its elder sibling, not its kid | read by `EffectTable::bound_target`, for every caller (the foreach scans too) |

**Lessons.**
- A purity claim is per call, not per op name, when an operand (a format)
  can change it. A consumer's refusal behind dead-code removal is no refusal.
- Replacing a duplicated handler with the shared one changes what the
  copy did *besides* the bug: diff its side effects (here the in-place
  rebind a pre-scan counted on) before the sweep, and read the sweep's
  SAME -> REFUSED rows, not only WRONG -> SAME.
- A write scan keyed on "the parent of the place" misses tr///, whose
  target is a sibling; ask `bound_target`, the one fact.
- The deparser is no witness of a copied iterator (it spells an aliasing
  foreach); assert translation there and let chalk's rows check the value.

Related: [[a-write-back-hears-every-version-of-its-slot]], [[the-fifteenth-final-audit-s-wrong-answers]].
