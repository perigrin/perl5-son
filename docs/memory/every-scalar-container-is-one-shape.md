---
name: Every scalar container is one shape
description: 2026-12-16 chalk %Scalar = { %Slot, %Meta* }: every %Slot* that can reach t2_mop_load must sit in one, the runtime's own cells ($@'s @t2_err) included, or the meta read is garbage (lli exit 139)
type: project
---
Chalk's scalar containers became `%Scalar = { %Slot, %Meta* }` (chalk d01c21009,
c35aca131). A `%Slot*` still points at the slot; `t2_mop_load` / `t2_mop_store`
read the meta beside it.

**Why:** census lost 23 cases to lli exit 139 once the meta was read: `global_of`
hands `$@` the runtime's own `@t2_err`, a bare `%Slot`, so the "meta" was the
next global's bytes. Two more traps: a named type a constant expression sizes
must be defined before that constant (lli: "base element of getelementptr must
be sized"), so `%Meta` and `%Scalar` live at the top of the runtime; and a
global's old name stays valid as an `alias` of field 0.

**How to apply:** any new place a scalar can live (a runtime global a program
name maps to, a new allocator, a pool) allocates a `%Scalar` with a null meta
and hands out field 0. Grep `global_of` and `malloc(i64 16)` when adding one.
A segfault after a container-layout change: look first for a cell of the old
shape.
