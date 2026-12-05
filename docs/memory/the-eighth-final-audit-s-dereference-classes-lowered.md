---
name: the-eighth-final-audit-s-dereference-classes-lowered
description: "Audit 8 R1 R2 R25 R26 R27 lowered, not refused (f8-c/f8-c-c, 2026-12-05): a wrong-kind deref is a pinned deref of the value and a fresh literal; `$$undef` stores Ref[anon]; overload-by-name table on the class, overload_binop, conversions ask \"\" / 0+, no fallback stops loudly; each tied-scalar read is tied($c)->FETCH; `defined &$n` is builtin sub_defined"
metadata:
  type: project
---

Supersedes the refusals of the-eighth-final-audit-s-dereference-classes-refused.md.

- **R1.** Where deref_dies_of says the stamp's kind dies, the rv2av/rv2hv step
  makes a PostfixDeref of the value pinned with its site (ON_VALUE, $KIND_DIES)
  and hands what takes it a fresh `make_unique` literal of the right kind,
  `_pin`ned (else chalk: "not made where it runs"). Reset $KIND_DIES after, or
  the consumer is pinned twice. rv2gv / `\&$n` of a known wrong kind: an Unwind
  of perl's message (`_symref_dies_message`, `_die_here`).
- **R2.** `$$n` (MOD|SPECIAL) of a `my` not known defined stores
  `$n // Ref[anon](undef)` (Ref[anon] alone for stamp Undef) and derefs it
  (docs/research/2026-12-05-wire-ref-anon.md). In an eval body the `my` is
  demoted to memory -- which LOSES ITS STAMP: the deref must then be pinned as
  may-die, or `\$$n` of a hash ref in an eval lived (7 WRONG, caught by rerun).
  `$$qr` in chalk: the qr's pattern string in a "body" cell.
- **R26.** A tie of a `my` scalar on the straight line (`_on_straight_line`)
  marks %TIED_SCALAR; each later padsv read is `Call(method FETCH,
  [Call(builtin tied, [var])])` pinned -- and NOT noted as an alias operand
  (_note_alias_operand re-read the PadAccess and Print took that). A tied
  element's `++`: the inc arm's own read is made with ON_VALUE off and pinned
  once (via _pin_tied_read for its Exc edge); before, two FETCHes.
- **R27.** `defined &$n` -> `Call builtin sub_defined [v, Constant pkg]`;
  chalk t2_sub_defined looks the name up in t2_stash_table.
- **R25.** classes.<pkg>.overloads `{key => method}` (+ overload_fallback),
  read from the `(key` globs over overload::nil, AFTER skipping `((`/`()` and
  only for the packages that have one (B::SoN's own JSON::PP::Boolean has
  `()`). `+ - *` of a maybe-object is overload_binop. PERL DIES with no
  handler and fallback undef -- even `eq`, `==`, `+` with only `""` defined,
  and stringify with only `+` (measure with a table of ops before assuming
  autogeneration): chalk stops loudly there (t2_ov_state), and string
  comparisons/`x` of a maybe-object are refused in B::SoN. Chalk's numeric
  path for refs is t2_slot_numify (t2_slot_sub etc. never call t2_slot_num).
  The first, too-wide refusal (any overloaded class) cost Math::BigInt
  programs their wire.

**How to apply:** rerun the class probes after any change to demotion or
stamps -- a stamp lost to memory silently unpins a die.
