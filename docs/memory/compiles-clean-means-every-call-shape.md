---
name: compiles-clean-means-every-call-shape
description: "Test::Chalk compiles clean" was only ever its probes; the claim is every way t/ calls it, in ONE program
metadata:
  type: feedback
---

An earlier session reported that Test::Chalk compiles clean. It had
compiled only its own probes. The owner asked how `ok(1, 'a')` could
compile when `my ($test, $name) = @_` was refused. Then they asked for a
test of *the way it is used* in t/, as a single program: "we only care
if all pass". 221 programs would mean 221 compiles.

**Why:** a module compiles per call site, because the arguments' kinds
decide the lowering. A claim about the module alone says nothing about
its callers.

**How to apply:** tools/test-chalk-call-census.pl writes
t/data/test-chalk-call-shapes.tsv: each call's function, argument
position and argument kind. t/bootstrap/ir/test-chalk-every-call-shape-
compiles.t builds one program with one call per row and compares its
bytes with perl's. Heap addresses are masked, since no two runs share
them. Rerun the census when t/ changes. Before claiming a module
"compiles", name what was compiled.
