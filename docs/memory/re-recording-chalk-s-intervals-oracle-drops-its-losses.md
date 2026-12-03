# Re-recording chalk's intervals oracle drops its losses

Chalk's `CHALK_RECORD_INTERVALS=1` rewrites t/bootstrap/ir/data/integer-intervals-oracle.tsv
from what the analysis proves NOW, so every proof listed as LOST (the oracle had it,
the analysis does not) silently leaves the file -- 18 lines on 2026-12-03.

**Why:** the oracle names a node partly by B::SoN node ids (`ArrayLiteral#5|Phi#8`),
so a producer change that reshapes the graph renames a sound proof: chalk's
t1-integer-intervals-prove-nothing-new.t shows one NEW plus one more LOST.

**How to apply:** for a rename, edit that one line by hand and say "rename" in the
chalk commit; re-record only when the losses are meant to go, and diff the file first.
