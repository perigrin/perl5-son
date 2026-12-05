---
name: a-later-sub-of-the-same-name-wins
description: "FromOptree.pm is one 28k-line package: a helper added under a name already used further down is silently replaced by the old one (only a 'redefined' warning on stderr); grep `sub NAME` before adding a helper"
metadata:
  type: feedback
---

f8-b added `_later_siblings` (climbing nulls, dropping the call's code op)
near `_strip_null_up`; an older `_later_siblings` (plain siblings) sat
20k lines later in the same package. The later definition won, so the new
one was dead code and its callers ran the old semantics -- the only sign
was "Subroutine _later_siblings redefined" on B::SoN's stderr, which the
audit harness discards.

**Why:** both are `sub` declarations in one package; perl keeps the last.

**How to apply:** before adding a helper to lib/SoN/FromOptree.pm, run
`grep -n 'sub NAME\b' lib/SoN/FromOptree.pm`. After a change, run
`perl -Ilib -MO=-q,SoN,json -e 1` and read stderr for "redefined".
