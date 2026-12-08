---
name: one-wire-cache-keyed-on-every-input
description: "Task #39 (fast-gates, 2026-12-08): SoN::WireBatch share => DIR, a wire cache keyed on every input that can change the bytes; the gates export SON_WIRE_SHARE so the probes gate's wires serve chalk's wire-verify.t and the ratchet's chalk lib serves it too; the ratchet's own probes stay apart (another path). A `use POSIX` probe's wire depends on the hash seed"
metadata:
  type: project
---

Branches fast-gates (producer) and fast-gates-c (chalk). Follows
[[the-gates-share-one-load-of-b-son]], whose "one wire cache is not possible"
held for the ratchet's probes only.

**What each gate compiled (fastg2, measured).**

| consumer | files | opts | PERL_HASH_SEED | -I after B::SoN | PERL5LIB (prove) | cwd |
|---|---|---|---|---|---|---|
| probes gate (AuditProbe::precompile) | chalk `t/data/audit-probes/*.pl` (23594) | json,not_package=SoN | unset (random) | none | none | chalk |
| chalk wire-verify.t | the same probes + chalk lib (227) | ...,partial | 0 | lib | chalk lib:t/lib | chalk |
| ratchet (wire-verify.pl) | producer `docs/.../probes/X/*.pl` (23423), corpus (tmp), chalk lib | ...,partial | 0 (+PERTURB 0) | lib (job dir) | producer lib | producer / chalk |

**Shared now (SoN::WireBatch share => DIR, gates.sh exports $OUT/share).**
The key: B::SoN's lib files, the server, the XS, the perl; opts; -M; the -I
list in order (batch's and job's are one list); the cwd (abs_path); the file
path as given and its bytes; PERL*/LC_*/LANG env but PERL5LIB, which a shared
compile runs WITHOUT. Only status 0 is kept; each hit is a line of
hits.jsonl; tools/wire-share-check.pl compiles 200 hits again, a wire not
byte-identical is a MISS (two fresh compiles that disagree are UNSTABLE).
- Probes: wire-verify.t calls AuditProbe::precompile (the gate's own compile,
  now under PERL_HASH_SEED=0) and keeps the status-0 wires; the rest (9
  probes perl rejects) it compiles with `partial` as before. The probes gate
  runs before the chalk suite.
- chalk lib: wire-verify.t now compiles it under PERTURB_KEYS=0 too, and
  wire-verify.pl names B::SoN's lib without `tools/..` (a GAP's text carries
  it) and compiles chalk's lib first.

**Proofs, all 23594 probes (the gate's compile vs fastg2's wire-verify.t
cache):** 23300 byte-identical, 284 duplicate contents (not the cached one),
9 no wire without `partial` (perl's errors), 1 differs: yyo14 (`use POSIX`),
whose wire DEPENDS ON THE HASH SEED (three random seeds, three wires; seed 0
always one). So `partial` (read only in the `$?` die), -Ilib, PERL5LIB and
stderr capture change no probe's wire; the seed does, for POSIX. chalk lib:
ratchet vs wire-verify.t, 213 identical, 13 only the `tools/../lib` path in
a GAP text, 1 (Bootstrap::Runtime) dl_librefs addresses, as ever.

**Result (fastg3, 0036331b / 97445164, machine otherwise idle) vs fastg2:**
producer-suite 54m28 -> 45m37; chalk-suite 98m46 -> 37m38 (wire-verify.t
~67m -> ~12m, all its wires taken: 23538 hits; grammar-conformance.t first
by f533939a); probes 46m30 -> 63m37 (now beside the ratchet, not after it);
ratchet 109m07 -> 101m11; corpus 5m39 -> 8m22; census 1m43 -> 1m39; deparse
3m27 -> 3m25; share check 15 s (200 of 200 the same). Wall 3h22 -> 2h29.
Every probe verdict and its text the same as fastg2's; every count held.

**Not shared: the ratchet's probes.** Another path (the wire carries it),
another set (23423 vs 23594). Sharing would change what it checks.

**Lessons.**
- A cache that serves a test of the cached thing hides it: share is a param
  each consumer passes, never read from the environment by WireBatch itself
  (t/son-fork-server-matches-mo.t must compile).
- prove sets PERL5LIB to absolute lib dirs, different in each suite: a key on
  the environment misses unless the shared compile drops it.
- A wire can depend on the hash seed (yyo14); the probes gate compiled it
  under a random one until this change.
- Compare a cache by content sha with its first file's path: chalk's
  wire-verify.t keys by content, so a duplicate probe carries another's path.

Related: [[the-gates-share-one-load-of-b-son]], [[a-fork-server-unit-is-not-the-main-program]].
