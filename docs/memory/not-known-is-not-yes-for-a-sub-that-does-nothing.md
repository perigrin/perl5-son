---
name: not-known-is-not-yes-for-a-sub-that-does-nothing
description: A helper that answers undef for "not known which" must first answer "none at all"; an accessor that shifts @_ was taken for one that writes it
type: feedback
---

`_args_written` (which arguments does a sub store into) gave undef, "not known", for every sub that
shifts @_, also for one with no store. T2 then refused `$self->get * 2 + $k`.

**Why:** T2 still compiled its own source, so that check did not show it; one old test of the 854 did.
**How to apply:** test a new question on a sub that does nothing, one that only shifts, and one that stores.
