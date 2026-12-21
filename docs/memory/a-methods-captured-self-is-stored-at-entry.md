---
name: a-methods-captured-self-is-stored-at-entry
description: "A class-feature method whose closure captures $self keeps $self in a heap cell (pad_slot); B::SoN's methstart writes no Assign, so chalk stores the invocant there at entry (Calls.pm) -- without it `$self->m` after the closure called a method on undef"
metadata:
  type: project
---

Found self-hosting WireCheck::_shared_aggregate_read_before_a_call
(2026-12-21): `my $call = sub { $self->_inputs(...) }` then
`$self->_inputs($n)` in the method died "Can't call method on an undefined
value". The first `$self` read (promoted) used the argument; a later one,
passed as a place (the invocant), was read through the cell, which nothing
filled. A sub's signature parameter works, since B::SoN assigns it.

**Why:** a variable that lives in a cell must get its first value in that
cell; implicit bindings (methstart's $self) have no Assign to do it.

**How to apply:** when a variable moves to a heap cell, check every way it
gets its value, including ones the wire leaves implicit (the invocant, a
foreach variable, `our`).
