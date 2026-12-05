# A list assignment's value is its targets; a sub's value is its caller's context

Branch f8-a (producer) / f8-a-c (chalk), 2026-12-05. Audit 8 classes R8 R17 R18
(part 1) and R11 R15 R16 R23 (part 2). Both changes approved by the user.

## Part 1: a list assignment read as a list is its targets, as lvalues

perl: `(LHS) = RHS` in list context yields the LHS as lvalues after the store
(`for (($x,$y) = ...) { $_ .= "!" }` changes $x and $y; an `undef` slot yields
the RHS value at its position, a temporary; `@a`/`%h` yield their elements).

**No new node kind and no new field.** The shapes exist:

| consumer | the item for each target | existing shape |
|---|---|---|
| a plain list (print, join, a count) | a read of the target at the Assign's version | `PadAccess`/`EntryDef`/`Subscript` with `mem_in` = the Assign |
| a sub call's argument, a foreach/map/grep alias list | the target itself | `fields.place` (design 1, 2026-11-24) |
| `\( ... )` | a reference to each target | `Ref [read]`; an aggregate target `Ref each` |
| an `undef` slot | the RHS value at that position | the value node |
| an array or hash target | its elements after the store | the aggregate read at the Assign's version |

The defects were the producer's, not the wire's:
1. `_address_taken` did not demote a `my` scalar that is the target of a list
   assignment handed to a call or an alias list, so its place named memory no
   store wrote (`f(($y,$x) = split ...)` read `,`).
2. At a call whose argument ops do not line up one to one with its values, a
   value was made a place of whatever variable it read: after `($x,$y) =
   ($y,$x)` the item for `$y` is a read of the old `$x`, and became `$x`'s
   place. The items now come from the assignment's note (`%ALIAS_OPERAND`
   multi: depth and target), each the place of its own target.
3. An `undef` target, an aggregate among scalars: the Assign was pushed as one
   item (counted 1). Each slot is now pushed as in the table.

The verifier's V12 (an alias carried as a value is private) and the loader's
L10 (a place's structure and consumers) already cover these shapes; `Ref`
takes a read, as `\($x, $y)` does. Nothing new to check; no version bump.
Readers of the old shape see the same node kinds in the same positions.

In scalar context `\(@a = LIST)` is a reference to the last element after
the store (`Ref` of a `Subscript` at `$#a`, refused by name where the list's
count is not known), and `\(%h = (K, V))` one to `$h{K}`.

Stays refused, by name: `\(substr(...) = ...)` (perl's LVALUE reference: no
place for a substring on the wire, and chalk's runtime has no LVALUE kind;
trb812), `\(%h = ...)` other than one key and value in scalar context.

## Part 2: a sub's value is computed in its caller's context, threaded in

The user's rule: a sub's value is computed in its caller's context, threaded
in, never guessed and never computed twice. `wantarray` is only a read of it.

- **The call site's context**: `Call.fields.want` (`list`, `scalar`, `void`),
  as now. A node that is itself (a way into) the sub's value and that perl
  evaluates in the sub's caller's context has `want: "caller"`: a sub call
  of no stated context (a tail call, by name, by a code reference or as a
  method), or a builtin TypeLibrary's `list_in_list` names (keys values each
  reverse sort localtime gmtime caller ...). It is the only change to the
  wire: a field value; no input is added, so no reader of the old shape
  misreads an argument.
- **The sub's context input**: the context the call that entered the sub was
  made in. On the wire it is read where a value needs it: by a `want:
  "caller"` node (implicitly) and by the `Wantarray` node (no inputs; one per
  read). The other context-dependent ways need no field, their kind says it:
  a match (`RegexMatch`/`Match`), `()` and a list written out (an
  `ArrayLiteral` of no symbol stamped Array/List: its items, or the comma's
  last item in scalar context; a `[...]` is ArrayRef, one value).
- **One value, not two faces.** The merge of the sub's exits is one Phi whose
  ways are each made in the caller's context; the Return has one input. A
  sub whose last statement is an `&&`, `||`, `//` or `?:` with an empty-block
  arm gets `()` for that arm (it was an undef Constant). The producer's
  refusals of R11 R15 R16 R23 (`a sub whose value merges a way perl evaluates
  in its caller's context`, `... is caller's`, `a sub whose last statement
  gives no value the walk kept`) are gone. (The older two-face Return of a
  returned list and its scalar, for list items, is left as it was.)
- **Through a code reference or a method call** nothing differs: the context
  is the call's `want`, set by the caller before the call whatever the callee
  turns out to be (chalk: `SetWant`), and read by the callee.
- **`wantarray`** lowers to a read of the same context input: no separate
  path. Void is the third value of the context (perl's undef): chalk's
  runtime adds `@t2_void` beside `@t2_want` (list or scalar), both set by
  `SetWant` and read at the sub's entry.

**Verifier (SoN::Verify V15, `want-caller`)**: a node with `want: "caller"`
is in a sub graph (not the program), and every reader of it is the Return
(its value) or a value Phi or choice (And Or DefinedOr TernaryExpr) that is
itself so read. A value used elsewhere is evaluated in a context the walk
knows, and must say which. **Chalk's loader** (WireCheck
`_caller_context_values`) refuses the same, by name. **Readers of the old
shape**: the deparser read a call of no `want` as one in its caller's
context; it reads `caller` the same. `tools/wire-verify.pl` reads no `want`.
The wire version stays 2: the field value is new, and a reader that does
not know it sees an unknown context, as a missing `want` was.

**Chalk** makes a `want: "caller"` way by the runtime context the caller set:
a Select of the list reading's reference and the scalar reading, each made
only where it costs nothing more (one read of the hash, of the stack, of the
clock); a call hands the context on and returns what its callee made; an
eval that may die gives the empty list where it died (its join Phi, eval_want
list). A builtin whose second reading chalk does not know is refused by name.
