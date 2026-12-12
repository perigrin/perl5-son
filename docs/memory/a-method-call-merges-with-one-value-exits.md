---
name: a-method-call-merges-with-one-value-exits
description: "_build_single_exit refused every merge of a method/code-value call (count unknown) with another exit (audit 7, V4: chalk printed 167 for 367). Since audit 8 the call takes the caller's context, and chalk prints perl's answer beside exits of one value each ($x, an element, a constant, a sub's call, a ?: of them). Now refused only beside `()`, a bare return, an array, a list ?:, or anything not shown to be one value. Unblocked File::Temp::_wrap_file_spec_tmpdir. The deparser refuses the call inside a ?: arm (it bound it to a $eff)"
metadata:
  type: project
---

Found compiling chalk's t/** (2026-12-12). The refusal was right when made
and went stale when a later fix (want: caller) removed its cause; two tests
(producer deparse V4, chalk llvm-a-recursive-closure) still asserted it.

**Why:** a refusal outlives the bug it guarded. Before lifting one, re-run its
original failing case through chalk (V4 printed 367 now) and find which
shapes are still wrong (`1 [b]` for `2 [a b]` beside a list) -- keep those.

**How to apply:** whitelist what is safe, refuse the rest. Tests:
t/a-method-call-merges-with-one-value-exits.t (producer),
t/bootstrap/ir/llvm-a-recursive-closure.t (chalk, through lli).
Next blocker for those tests: File::Temp::_gettemp (slice alias).
