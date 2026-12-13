---
name: Zero producer refusals in chalk
description: Owner target — B::SoN refuses nothing in chalk's lib/ or t/
type: feedback
---
Owner (2026-12-13): "There should be nothing in chalk that the producer refuses."

**Why:** self-hosting chalk's lib and t/** is the priority; every SON refusal (and every LOAD
caused by a refused callee or by a module's file-level code) blocks it.

**How to apply:** measure with scratchpad selfhost run4-lib.sh / run4-t.sh, rank refusal classes
by subs/tests, lower them top-down (TDD, gates, topic branch then ff pu). Where a refusal
cannot be lowered soundly (e.g. string eval of code built at run time), ask the owner whether
to change chalk's code instead — never leave it silently.

Owner (2026-12-13): "We shouldn't have string eval anywhere in chalk." chalk lib/ has none (keep it
so). Tests that string-eval generated code (`eval $generated` etc., 95 of 999) are SKIPPED from the
self-host compile, by owner's choice — not converted. `eval q{...}` inside probe text is data, fine.
Owner follow-up: "If we do it needs to be rewritten." — any string eval found in chalk code is
rewritten away, not worked around; a guard test in chalk forbids it in lib/.
Owner: "For now we run them but skip trying to compile them." — the 95 string-eval tests stay in the perl suite; only the self-host compile skips them.
