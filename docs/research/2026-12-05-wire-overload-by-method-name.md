# Wire: operator overloading by method name (2026-12-05, f8-c)

Audit 8 R25 (tro31 trs374 trs375): `use overload '+' => "add"` names a
METHOD, resolved on the operand's class when the operator runs (a subclass's
`add` wins: tro31 prints `W::add`). The wire had no word for overloading:
`V->new + 1` added an address, `V->new . ""` gave `V=HASH(0x...)`.

## The change

**1. A class's overload table rides with the class.** `classes.<pkg>` gains
`overloads`: `{ "<op key>": "<method name>" }`, the keys as `use overload`
spells them (`+`, `""`). B::SoN reads it after BEGIN: an entry is the `(op`
glob of the package's own stash whose CODE is `overload::nil` and whose
SCALAR holds the name (overload.pm's own record of a name handler).
Additive: an old consumer ignores it.

**2. Chalk keeps it where perl does.** At start-up (make_mop) each entry is
`t2_ov_set(class, "(" . key, name)`: the name stored in the class's runtime
stash under `(+`, `(""`. A global flag says some class has one; with it
unset no operator looks.

**3. Resolving a handler goes through the MRO.** `t2_ov_find(class, key)`:
the class's own entry, else each `@ISA` parent's, depth first (perl's DFS
MRO, as `t2_isa_walk`). The name found is then resolved as a METHOD on the
operand's own class (`t2_mresolve`) and called with
`(operand, other, swapped)` -- swapped perl's `1` or `''`.

**4. Which operators consult it** -- only where an operand is a blessed
reference whose class (or an ancestor) has an entry:
- `+ - *`: B::SoN makes such an op, where its program has a name handler
  for it and an operand is not known to be a plain number or string (stamp
  Object, BlessedRef, Unknown, Scalar), the builtin
  `Call overload_binop [Constant key, a, b]` (Scalar, pinned: it may call a
  method). `t2_ov_binop` tries a's class, then b's (swapped), else does the
  plain op on the two numbers.
- Conversions: `t2_slot_str` asks `""`, `t2_slot_num` asks `0+` then `""`,
  `t2_truth_slot` asks `""` -- of a blessed reference only. So `.`, `eq`,
  interpolation and print take the handler's string, as perl's fallback
  (undef: autogenerate from the conversion) does.

## Not covered (refused by name in B::SoN)

A name handler for any other key (`.`, `==`, `<=>`, `bool`, `nomethod`,
...); `fallback => 0` (perl dies where nothing is overloaded). A CODE
handler is not this record's: such a program is refused downstream as
before (its `use overload` BEGIN makes a sub).

Independent of f8-a's lvalue-target and call-context additions; adds one
class field and one builtin name (`overload_binop`).
