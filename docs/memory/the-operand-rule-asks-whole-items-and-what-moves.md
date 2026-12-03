---
name: the-operand-rule-asks-whole-items-and-what-moves
description: "Sixth audit U13-U17 (branch f6-c): a later item is asked whole, not by its value; values on the wire perl aliases in a foreach/map list; an element by index vs a later move (push moves no front index: ModSets `grows`); a flattened hash's values vs callee and later stores; a promoted read after a `local` sees a store by name. `my @e = (A), B` assigns only A."
metadata:
  type: project
---

Branch `f6-c` (2026-11-30), producer from a3448072, chalk au6-c.
Audit 6 (docs/research/2026-11-30-memory-model-final-audit-6.md, 4.6).
77 WRONG -> U13 15, U14 22, U15 14, U16 24 REFUSED by name; U17 2 SAME.

| class | root | fix |
|---|---|---|
| U14 | `_refuse_list_stored_later` asked a later item by its handed-on leaves: `do { $x = 9; "d" }` was `"d"` | later items asked whole (`@of`: each leaf's item) |
| U13 | `_refuse_aliased_call_list` skipped `$$r` (rv2sv of no glob), slices, sort/grep/reverse of scalars, `%h` as if placed elsewhere; all are values on the wire | refused where the body may store one (a reshape stores no value) |
| U16 | an element is `Subscript [@x, 0] place=true`, read late; a flattened array is a place in a call/map | `_refuse_moved_handed_on` (calls, foreach, map, grep); `_elem_alias_refused` sees a later operand's own reshape, not only calls'; ModSets marks push `grows` |
| U15 | a hash flattened hands on its value SVs; the wire passes the hash's value | `_refuse_hash_values_stored`: callee stores (any hash), later items' stores (package hash or through a reference; a `my` hash is read where its list is used) |
| U17 | AliasProof::effects (and V14's quiet rule) exempted a store by name after a `local` -- right only for a read BEFORE the local | the walk back stops at the read's version |

**Lessons.**
- `my @eff = ( LIST ), MORE;` assigns LIST only: `=` binds tighter than
  the comma. It hid both new rules until a debug warn showed `@eff` empty.
  Wrap the whole right side: `my @eff = ( ( LIST ), MORE );`.
- The first sweep of all 2307 u/ probes found 26 SAME -> REFUSED: the
  whole-item check also hit leaves the consumer re-reads itself (a top-level
  variable, `++$x`, an op='s/`.=` target, `x`, `values`), a `do` of
  statements (copies), `xor` (a new value, now in EffectTable), and a folded
  `1..3` (a constant array). Narrowed; 9 stay refused by choice (uk222
  uk224 uk226 uk227 uk228 uk238 uk240 uk362 uk364: chalk right by shapes
  the rule cannot tell apart -- `$x[$#x]` with push, `@x = sort @x`, a
  package hash in a call or map). Sweep the whole probe dir, not only the
  class, before calling a rule done.
- Probe the neighbours through chalk before choosing a rule's edge: the
  same shape was right in one consumer and wrong in the next (a flattened
  array: plain list right, call and map wrong; a hash: `my` right,
  package/through a reference wrong; `f($a[0], push @a, 9)` right). The
  narrow rule cost no SAME probe that the broad one would have.
- A test callee `"@_"` reads `$"`, so the promotion pass does not promote
  its arguments: a promotion test needs a callee the proof calls private
  (`join ",", map { $_ // "u" } @_`).
- Not done: lowering U13-U16 (each needs the wire to say "this SV, not this
  index/name"). A callee's own reshape of an element or array argument is
  not refused: `f($a[0])` with `unshift` in f, `f(@a)` with `push` in f are
  right through chalk, promotion on and off.
