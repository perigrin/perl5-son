---
name: a-signature-callee-takes-its-arguments-at-entry
description: "'a call's argument perl hands on as an SV ... is read when the callee reads @_' is lifted where every callee reads @_ only before it stores or calls anything (a signature; ModSets::_read_after_store) and stores through no $_[N], and for `Name->new(...)` of a feature class (perl copies the params at entry). A `my sub` call now resolves (_callees padcv via _anoncode_cv). The refusal names which callee now."
metadata:
  type: project
---

Found ranking chalk lib's producer refusals (2026-12-13): 51 subs. Signature
callees lifted 9, feature-class constructors 3 more (39 left in the 18 modules).
What remains is "a later argument may store it" (an unknown method call among the
later arguments) and "a callee not known here" (dynamic methods): real hazards,
refused by name.

**Why:** a signature's argelems copy @_ into the parameters before the body
runs; perl's `class` constructor copies its arguments into a parameter hash
before any field initializer or ADJUST. Only a LATER ARGUMENT, evaluated before
the call, can store the SV perl handed on.

**How to apply:** probes in scratchpad af/g1-g4, n3, n4 matched perl through
chalk; `f($g // "d", $g = "q")` (perl `qq`) stays refused. Test:
t/a-signature-callee-takes-its-arguments-at-entry.t.
