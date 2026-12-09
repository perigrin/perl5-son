---
name: one-sweep-for-both-loop-instruments
description: "Task #39 (2026-12-09): loop-body-is-walked-once.t and pre-scan-agrees-with-the-walk.t each compiled corpus + ~24k probes (46% of the producer suite); one WireBatch pass now loads WalkCount and ScanAgree; gates 2h29 -> 1h43, verdicts identical. Run gates through the perl 5.44 env wrapper"
metadata:
  type: project
---

Producer 8dfcc976 (gates mg1). Follows [[the-ratchet-leaves-the-probes-to-chalk]].

**Measured first.** gates.sh now writes DIR/<suite>/secs/<file> (2a1b6afe).
On 4 cores the gates are CPU-bound: a gate's wall time in a run is mostly
the others' contention (the ratchet: 21 min alone, 72 in the gates). Cut CPU,
not order.

**Change.** The two instruments wrap different subs and print different
prefixes (REWALK/LOOPS vs ITER/SLOTS), so one compile carries both. A
WalkCount that counts each walk twice still yields REWALK in the merged pass.
1991 + 1979 s -> 6 + 1452 s.

**mg1 against sg1.** producer suite 57 -> 25 min, chalk suite 45 -> 39,
probes 46 -> 37, ratchet 73 -> 34; whole run ~1h43. Probes WRONG 0, changed 0.

**Next CPU.** chalk grammar-conformance.t 2366 s and
chalk-recognizes-its-own-source.t 1035 s (both parse chalk's lib).

**Lesson.** Start the gates with PATH=/opt/perl-5.44.0/bin and
HOME=/home/runner (scratchpad gates-to.sh). Without them the 5.44 tests skip
or fail (mg1's first try: 2 + 53 failing), and a test run alone passes on 5.42.
