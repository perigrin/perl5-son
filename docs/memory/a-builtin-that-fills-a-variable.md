---
name: a-builtin-that-fills-a-variable
description: open, read, sysread and the like that write a plain `my` variable do not show the write in the graph; T2 refuses them today
type: project
---

`my $x = 1; read($f, $x, 3); print $x`: B::SoN gives Print the constant 1. `my $x; open $x, '<', $file`
hands `open` the constant undef, and `defined $x` after it reads undef. An element, `read($f, $h{x}, 3)`,
is right. EffectTable's `stores_operands` names the builtins; the walk does not bind the variable again
after the call. (Found 2026-12-30, by Flow's tests for CORE.tpm's `:writes` marks.)

**Why:** a wrong graph, and silent. No program prints a wrong answer only because T2 refuses `read`,
`sysread` and a handle that is not a `my $fh` declared in the open.

**How to apply:** fix it in B::SoN before T2 lowers any of them. Flow cannot see it: the read is folded
before Flow runs.
