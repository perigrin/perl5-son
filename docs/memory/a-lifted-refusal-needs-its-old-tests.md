---
name: a-lifted-refusal-needs-its-old-tests
description: Lifting a refusal re-opens every case it guarded; rerun its old refusal tests, they name the cases the new lowering must also get right
metadata:
  type: project
---

Lowering a named sub's `state` lifted the bare-`state` refusal for scalars,
arrays and hashes alike, but only the scalar skipped the `my` reset. A bare
`state @l;` / `state %h;` was emptied on each call: perl's 2, chalk's 1, with
no refusal. The old refusal test (wire-a-state-variable-with-no-initialiser-
is-refused.t) failed and named exactly those cases.

**Why:** a refusal guards a class; a new lowering is usually written and
tested for one member of it. The old refusal test lists the members.

**How to apply:** when a change lifts a `die "GAP: ..."`, grep t/ for that
GAP text and run those tests before pushing. Each case that stops refusing
must move into a test that compares with perl, not be deleted.
