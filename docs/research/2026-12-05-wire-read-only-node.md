# A `ReadOnly` node on the wire (2026-12-05, audit 8 R3)

## The problem

`$_++ for defined $x` dies in perl -- "Modification of a read-only value
attempted" -- and chalk printed `alive`. `defined`, `!`, the comparisons,
`exists`, `wantarray`, a file test and an s/// without /g push perl's
immortal yes, no or undef (PL_sv_yes, PL_sv_no, PL_sv_undef): one scalar
each, read-only. A foreach, map or grep aliases it, a call hands it on in
@_, and a store through that alias dies. The wire carried only the value,
which chalk made a fresh, writable cell.

`ref`, `blessed` and an s///g push the immortal only when the answer is
false (no reference, not blessed, nothing substituted); a true answer is a
new scalar.

## The change

A new value node, `ReadOnly`:

- one input, the value; one field, `if_false` (0 or 1);
- its value is its input's;
- where a consumer aliases it -- a call's argument, a foreach, map or grep
  item -- the alias is perl's immortal: read-only, so a store through it
  dies with perl's message. With `if_false`, only a false value is the
  immortal; a true one is a new scalar;
- its stamp is its input's.

B::SoN makes one around the value of an op `B::SoN::EffectTable::
may_push_readonly` names, where the op's consumer aliases its list (a call,
a foreach, a map, a grep). A bare `undef` stays a Constant, which chalk
already keeps read-only. A match in list context (its captures are new
scalars) is not marked.

Chalk lowers it as its input's value; `arg_alias` hands on a reference to
one of three read-only cells -- yes, no, undef, as perl's three immortals --
holding the value (`t2_ro_imm`), or with `if_false` and a true value a fresh
cell (`t2_ro_imm_if_false`).

## Not this change

Separate from f8-a (list-assignment lvalue targets, call-context input) and
f8-c (run-time deref dies), and from this branch's `Copy`
(2026-12-05-wire-copy-node.md): no field, node or input of theirs is
touched.
