# A place as a `?:`'s arm in an aliased list (2026-12-05, audit 8 R5)

## The problem

`for my $e ($k ? $x : "d") { c(); print $e }`, `c` storing `$x`, printed
`a` for perl's `9`: perl's iterator is `$x` itself (a `?:` yields the
chosen arm's SV), and the wire held a merge of the arms' values -- an
If/Region with a Phi, the arm read as a store target -- so no place of
`$x` reached the list. Refused in audit 8 as "a foreach, map or grep over a
variable ... which its body may store by name".

## The change

A place (an `Access` node with `place`) may now be an arm -- input 1 or 2
-- of a `TernaryExpr` whose every user is an anonymous `ArrayLiteral` (a
foreach, map or grep list). Before, a place was legal only as an input of
a sub call or an anonymous `ArrayLiteral` (chalk's wire invariant L10).

- B::SoN makes it where a `?:` is an item of a foreach, map or grep list:
  each arm that is a variable or an element is its place, as a direct item
  is (`_alias_list_items`); an arm that is a value stays a value. The arm
  `padsv` is no store there (`_in_call_arg_ternary_arm`), so the `?:` is a
  selection, not an If.
- Its meaning: the item is the arm chosen, aliased -- a read of the item
  at a later version reads that variable as it then is, a store through
  the alias stores it.

Chalk: WireInvariant's L10 accepts it; `args_array` hands a `TernaryExpr`
to `alias_list` (which already chose an arm's aliases in a block of its
own); an element of such a list read at a version is read through the
list's aliases (`list_read_array`).

## Not this change

No new node or field. Separate from f8-a (list-assignment lvalue targets,
call-context input) and f8-c (run-time deref dies), and from this
branch's `Copy` and `ReadOnly`.
