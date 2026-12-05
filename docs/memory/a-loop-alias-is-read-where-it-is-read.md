---
name: a-loop-alias-is-read-where-it-is-read
description: "f8-b: audit 8 aliases/stores/operand order (R3 R4 R5 R6 R7 R19 R21 R22 R28) refused by name or SAME; a foreach binds its iterator to a value read where the pass begins, so a store by name before the read was lost; read-only values are an EffectTable fact; a Coerce is no copy in chalk"
metadata:
  type: project
---

Audit 8 fix cycle, worker f8-b (producer branch f8-b, chalk f8-b-c).
Strategy "fail closed, then lower".

**What was done, by class:**
- R3 (store to a read-only value): `EffectTable::may_push_readonly` lists
  what pushes PL_sv_yes/no/undef (defined, !, comparisons, exists, ref, a
  match, a non-/r s///, file tests, wantarray). A foreach/map/grep whose
  body may store its iterator over such a leaf, or a call to a sub that may
  store through @_ (or an unknown one), is refused by name. A bare `undef`
  is left out: the wire's Constant is read-only in chalk already.
- R4 (write through an alias lost): an element item `$a[$#a]` marks its
  literal mutated (`_note_literal_mutation`) so a later read does not
  flatten @a as first built -- SAME. A slice handed to a call marks the
  array mutated. A map/grep over `%h` or a `?:` of an array, and an
  assignment to an assignment (`(($x += 1) *= 2)`) as an item, are refused.
- R5 (alias read stale): the walk binds a foreach iterator to its item's
  value where the pass begins; a store by NAME later in the body was not
  seen. Refused: a scalar item any store may reach, a hash element or
  `values %h` or an array beside other items the body's OWN ops store
  (a call's store into an element is read through the alias and stays
  lowered -- t/an-iterator-read-after-a-call-that-stores-its-list.t).
  Only a foreach, or a map/grep over a `?:`: a map's `$_` and a foreach's
  topic over an element or `values` are read where read (design B); the
  first cut refused 39 SAME probes for it (trf120...) -- sweep a new
  refusal before believing its scope.
- R6 printf/die lists ask the operand rule; R7 push/unshift and a
  multi-item foreach ask `_refuse_moved_handed_on`; R19 a post-op's value
  handed to an aliasing consumer is refused; R21 `local $h{k};` with no
  value is refused; R22 chomp of an assignment trims its target; R28 a
  copy of @_ refused when @_ is assigned after.

**Lessons:**
- **A Coerce is no copy.** chalk's Analysis retires identity Coerces, so a
  same-type Coerce on the wire still reaches `arg_alias` as the variable.
- **printf marks its operands OPf_MOD.** The operand rule took them for
  store targets.
- **`die` is walked before `_step`**: an operand rule hooked into the
  generic path never saw its list.
- **The optree B::SoN walks is peeped.** `$x .= "a"` is a multiconcat with
  TARGMY, no `padsv sM`: a scan for OPf_MOD pads misses it. Ask ModSets.
- **A demoted iterator over temporaries is rebound by `++`**, and a
  list-context range keeps no flip-flop state (pre-scan fixes).
- **ModSets marks an iterator handed to any call as stored** (`_direct`):
  a sub that passes its foreach-over-@_ iterator to a call is a P store.
  Rules keyed on `call_stores_through_args` inherit that.

Related: [[a-later-sub-of-the-same-name-wins]],
[[the-eighth-final-audit-s-wrong-answers]],
[[a-new-shape-breaks-every-reader-of-the-old]].
