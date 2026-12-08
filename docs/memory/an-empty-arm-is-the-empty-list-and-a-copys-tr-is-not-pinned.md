---
name: an-empty-arm-is-the-empty-list-and-a-copys-tr-is-not-pinned
description: "Audit 9 S1 S2 (perl544, 2026-12-07): a `()` arm of //, ||, && in list or the caller's context is built as the ?: with a `()` arm (_empty_arm_choice), not the undef floor; `(my $t = $s) =~ tr///` is not pinned over a pad read (s///'s rule), so it no longer writes $s; 12 WRONG -> SAME; ka165 (`$x // @e`) stays LOUD"
metadata:
  type: project
---

Branch perl544 (producer 1d1f5234 S1, 0b91abe8 S2; chalk 1286b429f the 12 rows).

| class | root | fix |
|---|---|---|
| S1 | the dor and and/or handlers filled an arm that pushed nothing with Constant undef; `()` (a `stub`) is the empty list outside scalar context | `_empty_arm_choice`: OPf_WANT list -> TernaryExpr over two fresh ArrayLiterals (E alone, none); want 0 (the caller's) -> TernaryExpr(E, `()` List), the shapes `_handle_cond_expr` already builds; scalar and void keep undef; only when the arm op is `stub` and no If was built |
| S2 | the tr handler pinned the Transliterate over what `sassign` left on the stack; with $s in memory that is `PadAccess $s`, and chalk reads a pinned Transliterate over a PadAccess as "write that slot, value = count" (`is_in_place`) | in the copy case, not pinned over a PadAccess (the RegexSubst rule at the walker's s/// site); the rebind/store of $t is its effect. The deparser's TransliterateCount over such an unpinned tr counts on a copy |

**Lessons.**
- A wire convention lives in the consumer: chalk's `is_in_place` (pinned + PadAccess subject) is what made a correctly placed node write the wrong variable. Read the consumer's predicate before deciding what a node "means".
- `$x // @e` (ka165, LOUD): the arm is a `PadAccess @e` stamped Unknown; a TernaryExpr of E and it gave one element in chalk (silent WRONG), worse than LOUD, so it was not lowered. A list-valued arm needs its own design.
- The deparser has the same defect for `my $n = ((my $t = $s) =~ s///)` with $s in memory (renders `$s =~ s///`); chalk is right there. Not fixed.

- Generalised by audit 10 T1: the copy's slot is `_assigned_my_targ`, shared by tr, op=, ++/-- and substr ([[an-in-place-op-on-an-assignment-writes-its-target]]).

Related: [[a-sub-s-value-is-its-caller-s-context-read-the-tail]], [[census-cause-tr]], [[the-ninth-final-audit-s-wrong-answers]].
