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
