---
name: probes-overlap-and-lib-tests-itself
description: Measured 2026-12-30 - 6,627 of 22,408 audit probes cover every chain of three nodes that all of them cover; next step is to choose and generate by coverage
type: project
---

perigrin asked whether the audit probes duplicate, whether they beat the code base, and whether there is
a better sample than one bug at a time. Counted on the wires (a chain: a node, what feeds it, what feeds that;
kinds only, no names or constants):

- 12% of the probes have the very graph of another. 2,370 cover every pair of nodes, 6,627 every chain of three.
- lib/ has 57,759 chains, the probes 71,791, both 15,765. Neither replaces the other. lib/ tests its own:
  the verifier, the self-compile and the self-hosted tests; but only where that code runs and its value shows.

**How to apply (offered, not yet approved):** a covering set before each push and all of them now and then; first put
old bugs back and see that the set still finds them, as covering a chain is no proof. The generator waits: when
chalk goes beyond compiling itself, other people's programs come first (perigrin, 2026-12-30, saw that those
combinations are covered then), and a generator, like the random tests of Rhei and pvm, is for when real code gives no more problems.

**The same check ran three times in a validation:** chalk's wire-verify.t, `tools/wire-verify.pl --probes` and
t/wire-verify-ratchet.t. Use the first; run the ratchet with `SON_RATCHET_NO_PROBES=1`.
Tests of the Perl twin take 1.5 of the suite's 70 minutes.
