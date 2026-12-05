---
name: a-sub-s-value-is-its-caller-s-context-read-the-tail
description: "Audit 8 R8-R18 R23 (branch f8-a): a sub's last statement is found through do and bare blocks; a merge of exits with a way perl evaluates in the caller's context (keys, a match, localtime, an unknown or recursive call, `()`) is refused unless it has a scalar face; an empty block or an if with an empty arm as the tail is refused; list builtins among a returned list get a face each; chalk: sort/reverse's list and a hash literal's items are list context, a call stated scalar is no tail call"
metadata:
  type: project
---

Branch f8-a (producer f8-a, chalk f8-a-c), 2026-12-04, from 055bb5e4 / b425f556 + audit 8.
Probes of the twelve classes (151 WRONG): SAME 95, REFUSED 56, WRONG 0.

| class | side | root | fix |
|---|---|---|---|
| R9 | producer | elided-return list found only directly in the body | `_sub_last_statement` descends `do {}` (leave/scope) and a bare block (leaveloop+lineseq); used by the list path, its scalar face and `_reread_exit_operands` |
| R10 | producer | `return (0, reverse @x)`: the item has want 0, stamped one value | `_list_return_value` gives a list builtin item a want=list copy and the last item a want=scalar copy (reverse keys values localtime gmtime caller); other list builtins refused |
| R11 R16 | producer | the exits' Phi is one value per way | `_refuse_caller_context_merge`: a value Phi with no scalar face whose way is a list builtin of no want, a match, `()` in a non-List merge, a sub call of no want other than a direct call of another sub (whose stamp comes after the walk) |
| R12 R13 | chalk | `_use_counts`/`_match_in_list` lacked sort/reverse (`reorders_list`), a HashLiteral, a list assign's non-last values | added; the wire was right |
| R14 | chalk | a Return of a direct Call want=scalar was a tail call | `_scalar_call`: not a tail, not handed on in a returned merge |
| R15 | producer | `{ ; }`, `if ($x) { }`, `eval { die }`: the walk took the `shift` | a bare block of a stub is the empty list (`_sub_ends_in_empty_list`); an empty block, an and/or/?: arm that is an empty block, an eval that may die: refused |
| R8 R17 R18 | producer | a list assign in list context is its targets as lvalues | refused in map/grep/foreach lists (one array still lowered), under `\`, as an argument from split/call/match or before a later read of a target, `() =` with an undef target; `\(substr(...) = ...)` refused |
| R23 | producer | `sub w { caller() }`: one face | caller (one node on the chain, L14) refused by name; localtime/gmtime get both faces |

**Lessons.**
- A refusal gated on "may a caller want a list" needs `_sub_value_listed`
  (void and scalar callers excluded), not `_sub_value_used`: the deparse
  tests call such subs only for one value, and a phase block's value no one takes.
- `ModSets::_user_subs` skipped a sub perl keeps in the stash as a bare code
  reference (no glob yet): `sub w { r(0) }` was no caller of r, so
  `_sub_value_used(r)` said unused. Fixed there (one place, 8 callers).
- A Phi's stamp, and a direct Call's, are set after the walk: a check at
  `_build_single_exit` cannot read them. Decide from what is known then.
- Perl precedence: `!grep { } LIST && X` puts X in grep's list; `my $v = A && B and C` drops C. Parenthesise grep.
- Copies of an effect on the control chain (caller) break L14: refuse instead.
- A test of the wire must read stderr apart: a warning mid-JSON breaks `decode_json`.
- All 10831 tr probes rerun: no new WRONG; 59 SAME->REFUSED (42 a list
  assign in a foreach list or beside a later read, 16 `eval { call() }` or
  an empty block as the tail, trs186 `values` in a merge), 2 REFUSED->SAME.
  The corpus lost Tie::Hash::TIEHASH (a method call as the tail): #graphs 1067.

Superseded in part (its refusals of R8 R11 R15-R18 R23 are lowered now): [[a-sub-s-value-is-computed-in-its-caller-s-context-threaded-in]].

Related: [[a-list-with-no-context-is-the-caller-s-list]], [[an-empty-item-pushes-nothing-and-class-is-the-instances]], [[the-eighth-final-audit-s-wrong-answers]].
