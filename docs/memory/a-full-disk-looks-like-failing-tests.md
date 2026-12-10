---
name: a-full-disk-looks-like-failing-tests
description: "2026-12-10: gates a11g1 failed on a full disk, not on the change: 64 producer files left .tmp, chalk wire-verify.t exit 28 (ENOSPC), ratchet 9 wires 'dropped'. df Avail ~0 = the session allowance is spent. Check df before a gates run; delete old gates outputs (~1 GB each) and finished scratch dirs"
metadata:
  type: feedback
---

Gates a11g1 (producer ff848d41, chalk 4d84c82e) ended after 56 min with a
producer suite PEND at 902 of 912 files and 64 "failing" files, probes PEND,
chalk's wire-verify.t exited 28 after 5 s, and the ratchet dropped 9 chalk lib
wires ("timed out, was killed or wrote no JSON"). All of it was the disk: `df`
showed 107 MB free. Exit 28 is ENOSPC; `.tmp` files in DIR/<suite>/rc are files
that never finished.

**Why:** each gates run leaves about 1 GB in its out dir, and old experiment
dirs in the scratchpad had grown to more than 10 GB.

**How to apply:** run `df -h /` before starting the gates, and keep more than
5 GB free. Delete the out dirs of runs already recorded, and the scratch dirs
of finished work. With the space freed, the same heads passed every gate
(a11g2).
