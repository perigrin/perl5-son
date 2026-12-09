---
name: the-ratchet-leaves-the-probes-to-chalk
description: "Task #39 (2026-12-09, owner's choice A): under gates.sh the ratchet sets SON_RATCHET_NO_PROBES=1 and measures the corpus and chalk's lib only; chalk's t/data/audit-probes took the producer's 23 missing probes (ww*, rev) so wire-verify.t covers them all; saved ~4 min of the ratchet, not the 50 expected"
metadata:
  type: project
---

Branches ratchet-leaves-probes (producer ae7e648d) and share-probes (chalk
45e347b31). Follows [[one-wire-cache-keyed-on-every-input]].

**Change.** The producer's docs probes (probes/w, r/v) had their own path, so
the ratchet compiled them apart from the probes gate. Chalk now holds them
(w/a1 -> wwa1, since chalk's wa1-wa3 are other probes; r/v -> rev). ya57 and
yp13 stay out: perl has no fixed answer. The ratchet run by hand still
measures the probes.

**Lost under gates.** The ratchet's graph-count floor on the probes. A missing
wire still fails chalk's wire-verify.t.

**Measured (sg1 against rtg2).** Ratchet 4574 -> 4354 s: the probes were not
its cost; the corpus or chalk's lib is (not yet split). Producer suite 2200 ->
3409 s and chalk suite 2242 -> 2676 s, unexplained (contention?). Verdicts
identical: probes WRONG 0, changed 0; census 426/0/0; corpus 222.

**Lesson.** Time a stage's parts before moving work out of it; the 50-minute
guess came from probe counts, not a timer.
