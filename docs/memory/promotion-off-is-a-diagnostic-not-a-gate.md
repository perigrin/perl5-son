---
name: promotion-off-is-a-diagnostic-not-a-gate
description: "2026-12-06, owner's ruling: the SON_NO_PROMOTE=1 probe sweep left tools/gates.sh; it is run when SoN::Promote or V14 changes, or to tell whether a WRONG is the pass's"
metadata:
  type: project
---
The promotion differential (audit 4, X5) swept every audit probe a second time
with SoN::Promote off, about an hour a push. Audits 5-7 used it only to
classify a WRONG the promotion-on sweep had already found; no record shows it
catching one alone. The promotion-on sweep is what ships, so a wrong answer the
pass makes shows there.

**Why:** the owner ruled it is not a gate (probe volume was slowing the push).
**How to apply:** do not put it back in gates.sh. Run
`SON_PROMOTE_DIFF=1 SON_CHALK=<chalk> prove -lv t/probes-with-promotion-off-are-not-wrong.t`
when SoN::Promote, SoN::AliasProof or V14 (SoN::PromotedPrivate) changes, and
when a WRONG needs its cause told apart.
