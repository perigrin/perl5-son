---
name: compare-a-candidate-with-pu-itself
description: a stored baseline goes stale; run pu on each probe that is not SAME, and list refusals of both producers side by side
type: feedback
---
audit-probes.pl's "(was X)" reads a stored BASELINE, often older than pu. Run pu's
own two checkouts on every probe the candidate does not match, and look for a
SAME lost. For wires, diff the `refused: probes` lines of wire-verify.pl.

**Why:** 18 programs were newly refused in 2026-12; 17 had a wrong wire on pu, one
(`$h{k} // "u"` before a `delete $h{k}`) was a right answer lost.
**How to apply:** a refusal is no proof the old wire was wrong. Look at the memory
version the old wire read; the deparsed text can print the right thing by luck.
