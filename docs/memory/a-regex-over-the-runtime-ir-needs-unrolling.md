---
name: A regex over the runtime's IR needs unrolling
description: 2026-12-13 -- a source scan's string-stripping regex silently matched nothing over Runtime.pm's 8000-line q-string; the no-@_ sweep's baseline was not green either.
---

Writing t/bootstrap/lib-reads-no-argv.t (no `@_`, `$_[N]`, bare shift, string
eval in lib), the scan blanked quoted strings with `'(?:[^'\\]|\\.)*'`. Over
Runtime.pm's one long IR string that passes perl's complex-subexpression
recursion limit and fails to match -- every `; @_` comment in the IR showed as
code. Unroll it: `'[^'\\]*(?:\\.[^'\\]*)*'`. Also, `<< and >>` in the IR text read
as a heredoc marker: a bare heredoc marker takes no space.

The baseline (pu 35d3e84dd, `prove -j4 -Ilib -It/lib -r t`) had 12 failing
files, all "GAP: a followed module's file-level code (Config: die)". Diff the
failing set against the baseline rather than expect 0.

The arity check for signatures: list callers per sub, scoped to the files
that can reach it (Builder methods: Builder*, Lower, Target::LLVM, two tests),
methods by `->name`, functions by `name(`; a common name (value, walk, check)
over the whole repo is all noise. Dynamic `$b->$m(...)` (FAMILY_VALUE) is the
one dispatch to look up by hand.
