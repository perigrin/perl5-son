# A `Copy` node on the wire (2026-12-05, audit 8 R19)

## The problem

`g($x--, c())` with `c` storing `$x` printed `9,c` for perl's `1,c`. The
value a post-decrement yields is the old value of its operand: B::SoN pushed
the read of the operand made before the store, the very node the store's
arithmetic reads. A consumer that aliases its list -- a call's arguments, a
foreach list, a map or grep list -- cannot tell that read from the variable:
chalk's `arg_alias` passes an element read as the element (`ElvA`/`ElvH`), a
`my` or package read at the call's version as the variable (`SRef`). Perl's
`pp_postdec` copies the old value into its TARG, a new scalar no later store
reaches.

`$x++` was right only by accident: its value is `old // 0`, a new node, which
`arg_alias` makes `Fresh`.

## The change

A new value node, `Copy`:

- one input, the value copied; no fields; no memory input of its own (its
  input carries the version it was read at);
- its value is its input's, as a new scalar: a consumer that aliases its
  list gets a fresh cell of it, never the place the input was read from;
- its stamp is its input's.

B::SoN makes one only where the post-op's value goes to an aliasing consumer
and the old value would otherwise be the store's own read (the case refused
in audit 8 with "the wire has no copy for it"). Everywhere else the wire is
unchanged.

Chalk lowers `Copy` as its input's value; `arg_alias` and the alias lists
find no place in it and make a `Fresh` cell, as for any temporary. It is not
`Coerce`: `Coerce` is hash-consed with its input and retired by Analysis as
transparent, so it cannot carry "a new scalar".

## Not this change

`f(++$$r, ++$$r)` (perl: `2,2`) needs the opposite -- the scalar itself
handed on -- and is not a `Copy`.

Separate from f8-a (list-assignment lvalue targets, call-context input) and
f8-c (run-time deref dies): no field, node or input of theirs is touched.

## Also (the same day, audit 8 LOUD)

B::SoN also makes a `Copy` around a value the walk knows as a `Constant`
where the op that pushed it makes a new scalar (EffectTable's
`pushes_new_value`) and its consumer aliases it: `set(1 + 1)` (a const perl
folded, PADTMP), `for ($x++)` of a known `$x`, `set(scalar(($x, $y) =
LIST))`. Chalk keeps a `Constant` read-only, as perl's literal; perl's TARG
or folded PADTMP is not. Not a literal, an inlined `use constant` (FOLD but
read-only), a `gv`, a foreach's package iterator, or an op that may push
perl's immortal yes, no or undef (`ReadOnly`). No field or input changes;
chalk's phase-block loader counts a `Copy` (or `ReadOnly`) as a value.
