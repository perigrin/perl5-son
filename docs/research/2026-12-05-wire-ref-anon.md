# Wire: `Ref.anon` -- a reference to a scalar perl makes (2026-12-05, f8-c)

Audit 8 R2 (tri0808 tri0848 tri0853): `$$n` of an undef `$n` where perl
makes the scalar -- a call's argument (`f($$n)`), `defined $$n`, `\$$n`
(rv2sv flagged OPf_MOD or OPf_SPECIAL) -- leaves `$n` a SCALAR reference to
a new undef scalar. The wire had no way to say "a new scalar": `\undef` is a
reference to a read-only constant (chalk's `const_ref`), and every other Ref
is to a place the program names.

## The change (one field, one meaning)

**Ref** gains `anon` (true, or absent): a reference to a **new scalar**,
writable, holding the operand's value when the Ref is made. Each time the
Ref node runs it is another scalar (as `\ do { my $x }`). The operand is a
value (B::SoN gives `Constant undef`), not a place.

- B::SoN: where the operand of `$$n` is a `my` scalar not known to be
  defined and the op autovivifies, the walk stores into `$n` (the `my` slot's
  binding, a cell's CellWrite, or a demoted slot's Assign, as an assignment
  to it is made) `Ref[anon](undef)` -- of a stamp Undef -- or else
  `$n // Ref[anon](undef)` (DefinedOr), and derefs that. The deref of a value
  of no known kind may still die (`\$$n` of a hash reference): pinned with its
  site. Inside a block eval's body such a `$n` is kept in memory (demoted, as
  `\$n` is): the body's rebinding of an outer `my` does not reach the join.
- chalk: `Ref` with `anon` is a heap cell of its own holding the value, its
  SRef (as `const_ref`, but writable and never refused for a scalar deref).
- Part of the content hash (`anon`): two are two scalars.

Nothing else changes; no node is added. Independent of f8-a's lvalue-target
and call-context additions.

## Also: builtin `sub_defined` (audit 8 R27)

`defined &$n` / `defined &{"name"}` -- a sub named at run time -- is a
`Call` with `builtin: sub_defined`, inputs `[value, Constant package]` (the
package the expression is compiled in, for an unqualified name), Boolean,
reads external. True for a code reference, or for a string naming a sub
that is defined when it runs; false for undef or a name with no sub; perl's
die for a reference of another kind. No new node; a new builtin name only
(chalk: BuiltinTable `sub_defined`, runtime `t2_sub_defined`).

## Not covered (refused by name, as before)

`$$n` of undef where `$n` is not a `my` scalar the walk can store into (a
package scalar, an element, an expression), and an undef known only at run
time (stamp not Undef: perl's autovivification there is chalk's run-time
`t2_sstore`, which stops loudly on a store through undef).
