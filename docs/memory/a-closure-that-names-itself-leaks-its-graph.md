---
name: a-closure-that-names-itself-leaks-its-graph
description: "Audit 8 gates: chalk's wire-verify.t ran out of memory at 4 GB over 23k wires; `my $f; $f = sub { ... $f->() }` in SoN::Verify, SoN::PromotedPrivate and chalk's WireReads held itself and the node index; use __SUB__, or hand the caller in as an argument"
metadata:
  type: project
---
`my $f; $f = sub { ... $f->(...) ... }` is a reference cycle: the closure
captures the variable that holds it. It is never freed, and neither is
anything else it closed over -- here the graph's node index. One wire's
leak is nothing; 23k in one process (chalk's t/bootstrap/ir/wire-verify.t)
grew ~140 KB a wire and died at the 4 GB ulimit after two hours.

**Why:** found when the probe count passed ~23k in audit 8.
**How to apply:** a closure that calls itself calls `__SUB__->(...)`. Two that
call each other: one hands itself to the other as an argument (PromotedPrivate's
`$quiet` -> `$quiet_sub`). t/wire-verify-frees-what-it-reads.t and chalk's
t/bootstrap/ir/wire-reads-frees-what-it-checks.t hold it with a weak
reference to every node. To find a leak: decode one wire, run one step 1000
times, read VmRSS from /proc/$$/status before and after.

**Scope:** this is perl's reference counting (perl frees no cycle before
global destruction), and these tools run under perl. Chalk does not copy
perl's memory management, on purpose (the owner, 2026-12-06): self-hosted,
an unreachable cycle that no DESTROY observes is chalk's runtime's to free.
