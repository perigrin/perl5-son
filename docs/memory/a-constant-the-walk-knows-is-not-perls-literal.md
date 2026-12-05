---
name: a-constant-the-walk-knows-is-not-perls-literal
description: "f8-b audit-8 LOUD: chalk keeps every Constant read-only (perl's literal), so a value the walk knows as a Constant but perl makes new -- `$x++` of a known $x, a folded `1 + 1`, `scalar(LIST = LIST)` -- died when an alias stored into it; such an op's value goes to an aliasing consumer as a Copy (_mark_copy, off _mark_readonly)"
metadata:
  type: feedback
---

`sub set { $_[0]++ } set(1 + 1)` and `$_ .= "!" for ($x++)` died "Modification
of a read-only value" where perl prints. The wire said Constant, and a
Constant is a literal to chalk's arg_alias and alias lists. Perl's literal is
read-only; the TARG or mortal an op pushes is not, even when the walk can
compute its value.

**Why:** constant propagation erases where a value came from. Which op made
it is the fact (EffectTable's pushes_new_value, `$op->folded` for a const).

**How to apply:** `_mark_copy` runs at every `_mark_readonly` site: for an op
whose consumer aliases (seen through a `scalar` op, which no step runs),
that pushes a new value, is not an unfolded const or a may_push_readonly
op, and left a new Constant on the stack, it wraps it in Copy (the R19
node). Not a foreach range's bound (enteriter OPf_STACKED): it aliases none,
and the Copy broke the range's iterator ("unnameable iterator").

Also from the same LOUD set: a count-only tr/// (OPpTRANS_IDENTICAL) of `$_`
stores nothing (it stored into a read-only map item); `set(do { @a })`
aliases @a's elements (a one-statement `do` is a `scope`, which hands on
what its op pushed -- `_do_value_up`), but `do { 1; @a }` is a `leave`,
which copies; and chalk's _element_repr reads a literal with @_ in it
(`my @c = @_` made where a store may change @_) as scalars, not arrays.

**The sweep's corrections (same day):** FOLD is not the test for a new
const -- an inlined `use constant` is FOLD too and read-only (`for (K) {
$_++ }` dies, trs037 went SAME->WRONG); the folded expression's SV is PADTMP
(`_sv_of($cv, $op)->FLAGS & SVs_PADTMP`), so _mark_readonly/_mark_copy take
$cv. A folded `-norequire` in `use parent` is a Copy in the BEGIN block:
chalk's phase-block loader must count Copy/ReadOnly as values, not effects
(tl05). The substr-assignment refusal is only where the body may store the
alias (trb803/807 only read it). And a Subscript is an Access with no
`sigil` method: ask `can('sigil')` (trb346 was an internal error).
