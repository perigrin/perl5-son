---
name: the-gates-share-one-load-of-b-son
description: "Task #39 (fast-gates, 2026-12-08): every batch of -MO compiles in the gates goes through the fork server (SoN::WireBatch), lli is lazy below 600 KB of IR, slow files start first; gates 4h50 -> 3h22, verdicts identical. orc-lazy is 8x SLOWER on a 1 MB module; one wire cache across gates is NOT possible"
metadata:
  type: project
---

Branches fast-gates (producer, from son-fork-server) and fast-gates-c (chalk,
from 0c4ca7760).

**What is wired.**
- `SoN::WireBatch->new(opts, jobs, timeout, stderr)->compile([FILE, OUT, CWD, DIR...], ...)`
  runs tools/son-fork-server.pl over a job file (not a pipe: jobs down one
  pipe and answers up the other deadlock past 64 KB) and returns OUT => `$?`.
  `SON_XS` names the built XS; without it the server sends every job to -MO.
- tools/wire-verify.pl: compile_ahead hands every uncached case to it (any
  --jobs); tmp-then-rename into the cache kept; dropped = a signal (the
  alarm is 14) or no JSON.
- chalk's AuditProbe::run_all precompiles all wires when SON_XS is set;
  run_probe reads the wire it is handed, or compiles it itself when the
  precompile was killed (so a TIMEOUT is still the probe's).
- tools/gates.sh builds the XS from the snapshot's FieldInfo.xs under
  `$OUT/xs` (the snapshot stays as copied) and exports SON_XS; `$OUT/lli/`
  holds links to everything beside the real lli plus an `lli` that execs it
  with `--jit-kind=orc-lazy`, as LLI and first on PATH (the census finds lli
  on PATH; Harness::LLI->tool finds llvm-as beside LLI).

- Also through it: the producer suite's two probe sweeps
  (t/pre-scan-agrees-with-the-walk.t `-M ScanAgree`,
  t/loop-body-is-walked-once.t `-M WalkCount`) and chalk's
  t/bootstrap/ir/wire-verify.t (lib + every probe). They were each suite's
  longest files.
- gates.sh starts the files measured at 40-70 min first (SLOW).

**Result (fastg2, machine otherwise idle) vs s12c:** producer-suite 92m23 ->
54m28; chalk-suite 86m13 -> 98m46 (chalk's wire-verify.t cache is keyed by
the producer's content, so it was cold: 24k compiles; and grammar-
conformance.t started 1001st -- fixed after by SLOW); census 1m50 -> 1m43;
corpus-gate 5m29 -> 5m39; probes 110m39 -> 46m30; ratchet 162m06 -> 109m07
(beside the suites); deparse 2m37 -> 3m27. Wall about 4h50 -> 3h22. Every
count the same; probes differ only in three LOUD texts (lli's path, orc's
renamed symbols).

**orc-lazy is not always faster.** Probes (~350 KB of IR): 2x faster. A
program with `use POSIX` (1 MB, a 5300-line main and BEGIN): 1.8 s eager,
15 s lazy; t2-the-stash-is-its-class.t (20 s limit) and t2-census-cases.t
adjacency-12_packages:1 (60 s) timed out -- empty output, exit 124. Both
compile by plain -MO, not the server. The wrapper runs eager above 600 KB.
`-O0` gains nothing over eager on probes.

**A gate run beside another agent's suite is not a timing.** fastg1 ran at
load 20 for hours (the other agent ran the same probe sweeps): the
producer suite took 260 min and the ratchet hit its 4 h limit -- chalk
modules ran past the 900 s per-compile alarm, and its batch renamed wires
only at the end, so the kill lost them (now each wire is kept as it ends).

**Server additions.** `--timeout S` (alarm in the child; it outlives exec,
so the -MO fallback is limited too; status 14 is not retried), `--stderr`
(OUT.err), a fallback is a job in a slot, not a wait in the loop.

**Not possible: one wire cache.** The ratchet compiles
docs/research/.../probes/X/NAME.pl (23423) with `partial` under
PERL_HASH_SEED=0; the probes gate compiles chalk's t/data/audit-probes/NAME.pl
(23594) without `partial`. A wire carries its file's path (every sub's
`file`), so the same probe at two paths is two wires. Sharing would change
what one gate checks. (For the ratchet's probes. The probes gate, chalk's wire-verify.t
and the ratchet's chalk lib do share now: [[one-wire-cache-keyed-on-every-input]].)

**Lessons.**
- The installed site_perl SoN.so is the XS every -MO of the gates loads (the
  snapshot's lib is only Perl). The server needs blib/arch first on -I; the
  rest of that XS is the same code (FieldInfo.xs unchanged since 066b0d0e).
- A perl that is not 5.44 on PATH loads blib/arch and dies at once ("Perl API
  version v5.44.0 of FieldInfo.c does not match"): export the PATH.
- An instrument's CHECK block runs once in the server, at its start:
  WalkCount reports through @SoN::ForkServer::AFTER_COMPILE there.
- Compare wires against a gate's cache with its paths: the ratchet's are
  `.../snap/producer/tools/../docs/...`.

Related: [[a-fork-server-unit-is-not-the-main-program]], [[the-gates-are-one-command]].
