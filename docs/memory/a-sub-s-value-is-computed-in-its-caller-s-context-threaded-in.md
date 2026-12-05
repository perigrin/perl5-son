---
name: a-sub-s-value-is-computed-in-its-caller-s-context-threaded-in
description: "The user's rule (2026-12-05, f8-a): a sub's value is computed in its caller's context, threaded in, never guessed or duplicated; wantarray is only a read of that context input. A list assignment read as a list is its targets as lvalues (no new wire shape). R8 R11 R15-R18 R23 lowered, not refused"
metadata:
  type: project
---

**The user's rule: a sub's value is computed in its caller's context,
threaded in, never guessed or duplicated.** `wantarray` is only a read of
the sub's context input -- not a separate mechanism. Refusing a class
whole is not done: lower it, and name each probe that cannot with its reason.

Design: docs/research/2026-12-05-list-assign-targets-and-the-caller-s-context.md.
Branch f8-a / f8-a-c, on top of [[a-sub-s-value-is-its-caller-s-context-read-the-tail]]
(whose refusals of R8 R11 R15-R18 R23 this replaces).

- Wire: a way into a sub's value perl evaluates in its caller's context is
  `want: "caller"` (a call of no stated context, a `list_in_list` builtin of
  stamp Unknown). A field value only: no input, so old readers do not misread.
  `()`, `(1, 2)` (an ArrayLiteral of no symbol, Array/List -- not `[...]`,
  ArrayRef), a match need no mark. SoN::Verify V15 and chalk WireCheck: in a
  sub, read only by the Return through value Phis and choices (ignore
  control, memory Phis and Exc as readers).
- Chalk: the context is `@t2_want` (list/scalar) plus a new `@t2_void`; both
  set by SetWant (second input: void) and read at entry; wantarray is
  Select(void, undef, Select(want, "1", "")). A sub that only hands its
  context on (a `want: caller` call) must also get SetWant from its caller.
- R8 R17 R18 needed no new shape: a list assign's targets as places (the
  pre-pass must demote them), `Ref each`, the RHS value for an `undef` slot.

**Lessons.**
- A builtin made in a stated context and then returned (`my $p = caller();
  $p`, SSA folds the copy) is the Return's value node: tell it by its stamp
  (Unknown only where no context was stated), or the scalar becomes a list.
- Every reader of "no `want`" must read `caller` the same: the deparser, and
  chalk's context-copy loader (`_returned_context_free_calls`) -- missing the
  second turned `eval { e0() }` as a way of the tail into one undef.
- A die path of an eval that is a way of the returned merge gives the empty
  list or undef by the caller's context (model it at the eval join).
- `map { } %$r`: a hash through a reference stays the list itself; wrapped in
  an ArrayLiteral its deref floated and the die was lost (tri1679).
- `git stash -- path` in a dirty tree stashes that file's whole diff: pop it at once.

**Second round (lower what was still refused).**
- trr04: a call's list result passed to a sub that takes no signature is
  flattened into a fresh list and handed out one by one (chalk Calls.pm,
  `_returns_a_list`). Never guess how many items it gives.
- R9: an aggregate flattened beside a call that stores into it is re-read
  at the memory after the store. An array is read as a Range slice of its
  count before the store, because a store past the end must not add items.
  `values %h` is read as a slice over the old keys. A whole hash is
  lowered only when no store can add a key. Keep these notes in a table of
  their own (`%AGG_OPERAND`). Putting them in `%ALIAS_OPERAND` made other
  rules re-read too (aum42 went WRONG).
- WireCheck W10: exempt a call only when it cannot reach the aggregate,
  walking into the subs it calls. An "after the read" exemption was unsound:
  aum43 went WRONG.
- tra158 stays refused. A `my` hash is flattened in a sub that holds no
  literal of it, so a new key cannot be ruled out, and the wire has no
  key/value slice to read it with.
- LVALUE reference (trb812): Ref `lvalue: "substr"` with V16. The chalk
  runtime keeps a table `@t2_lvalues` keyed by address; ref() says LVALUE;
  a read gives the substring now; a write is refused at run time.
  `sassign` leaves its value on the stack, so the substr store is
  `$sim->memory`.
- An LLVM label must not share a name with a value in the same function.
  `%cell` clashed in t2_sderef_cell.
- Runtime.pm is one single-quoted string, so every apostrophe in a `;`
  comment needs a backslash.
- Survey after round 2 (10813 tr probes against _tr_run1.log): REFUSED->SAME
  298, WRONG->SAME 150, WRONG->REFUSED 6; no SAME->REFUSED, no new WRONG.

**Third round (the last refusals).**
- tra158: Slice `kind: "kvhash"` holds keys(h) taken at the memory where
  the hash was pushed, plus h after the later items. That is the list
  perl holds, and a new key is not in it. Only "a key that may be new"
  upgrades the walk's verdict to reshape. Track that apart (`$kv_only`),
  so a delete or clear stays refused. The deparser cannot order a read
  before an effect for a `my` aggregate (its keys/values binding covers
  literals only), so it refuses kvhash by name rather than print a new
  key.
- A write through an LVALUE reference follows perl's magic_setsubstr. Its
  length becomes the new value's unless it was open or negative, and a
  negative offset moves by the change. Check against perl with a negative
  offset and a length; two writes in a row show it.
- An LVALUE reference names its variable through a substr Call, so every
  chalk rule that looks for `Ref -> PadAccess` misses it. `fresh_var`
  missed it (one cell for all passes: WRONG b2,b2) and so did the heap
  rule. Use `Ref::lvalue_variable`.
- A captured `my` reaches substr as a MakeCell (through a Coerce), not a
  CellRead.
- Survey after round 3 (10813 tr probes, -j1): REFUSED->SAME 328,
  WRONG->SAME 151, WRONG->REFUSED 5; no SAME->REFUSED, no new WRONG; every
  R8-R18 R23 class probe and trr04 SAME.
