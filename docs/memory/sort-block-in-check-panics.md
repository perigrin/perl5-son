---
name: A sort block in B::SoN's CHECK panicked
description: 2026-12-16 `sort { $a->{fieldix} <=> $b->{fieldix} }` inside B::SoN during CHECK died with "panic: pp_iter, type=0"; index by fieldix instead
type: feedback
---
`sort { ... }` with a block, run from B::SoN while perl is in CHECK, panicked:
`panic: pp_iter, type=0` (the sort block left a CXt_NULL context). Root cause not found.

**Why:** a perl-internal panic kills the whole compile, with no refusal by name.

**How to apply:** in B::SoN code that runs at CHECK, avoid sort blocks over records; place
records by their own index (`$fs[$_->{fieldix}] = $_`, then `grep { defined }`).
