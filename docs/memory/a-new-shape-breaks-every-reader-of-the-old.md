---
name: a-new-shape-breaks-every-reader-of-the-old
description: "f7-d merge: three chalk tests failed after f7-b, none a wrong answer. `sub { }` now carries the bare-return ArrayLiteral, chalk's do-nothing %SIG handler test knew only Start/Return/Constant; tk45 moved a compile failure from 'json, no unit' to 'no json', the audit-probe harness named it 'B::SoN:'; wire-verify.t needs `partial`; ref19's recursive closure stays refused (no proof a captured lexical holds this sub)"
metadata:
  type: project
---

Merging f7-a/f7-b/f7-c (producer f201baef, chalk eeff72f7) failed three chalk
tests. Each was a reader of the old shape, not a wrong answer.

- **`sub { }` is `Return(ArrayLiteral[], undef)`** since f7-b (a lone exit
  that is the empty list carries the bare-return faces). chalk's
  `Chalk::Impl::warn_handlers_do_nothing` allowed only Start/Return/Constant/
  MemStart in the handler's graph, so `$SIG{__WARN__} = sub { }` under
  warnings was refused again. It now also allows an ArrayLiteral of no
  inputs. The shape is right; the producer did not change.
- **tk45 moved where a compile failure shows.** B::SoN now dies at CHECK, so
  no JSON is written; the audit-probe harness
  (t/lib/Chalk/CodeGen/Harness/AuditProbe.pm) mapped "perl does not compile"
  only in its later "JSON but no unit" branch and prefixed the rest with
  `B::SoN:`. The mapping moved to the no-JSON branch (st3, uua33, uuf08,
  uuf09, uug56, uug64, yyk35: REFUSED either way, the reason now perl's).
- **chalk's wire-verify.t** dropped lib/Chalk/Target/LLVM/Node/*.pm (and the
  probes perl rejects): tk45 writes no wire without `partial`, which the
  producer's tools/wire-verify.pl passed and chalk's test did not. Now it does.
- **ref19 / llvm-a-recursive-closure.t** (`$w = sub { ...; return 0 if ...;
  $w->($n - 1) }`): refused by f7-b's "exits merge a call of an unknown
  callee". A narrower sound rule exists in principle -- the callee is the sub
  itself, so by induction every exit is one value -- but it needs a proof that
  a CAPTURED lexical is stored once with this sub, across every closure and
  every store form; `ModSets::_code_ref_of` covers a sub's own lexical and
  only padsv_store/sassign. Kept refused; the test asserts B::SoN's refusal by
  name and that chalk lowers nothing.
- An anon sub's GAP is warned (B/SoN.pm `skipped $anon_name`) but not put in
  `%REFUSED`, so chalk can only say "a closure of no sub". A refusal by name
  on the wire would need that.

**How to apply:** when the producer changes a shape or refuses earlier, grep
the consumer for every place that matches the old shape or the old failure
point (op-name allow-lists, harness branches keyed on what output exists),
not just the failing test's path.

Related: [[an-empty-item-pushes-nothing-and-class-is-the-instances]], [[the-seventh-final-audit-s-chalk-classes-lowered-or-refused]].
