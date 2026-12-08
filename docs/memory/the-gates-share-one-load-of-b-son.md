---
name: the-gates-share-one-load-of-b-son
description: "Task #39 (fast-gates, 2026-12-08): the ratchet and the probes gate compile through the fork server (SoN::WireBatch), every gate's lli is lazy. What it took: the XS built apart from the snapshot (SON_XS), a per-job alarm, stderr per job, fallbacks as jobs; one wire cache across gates is NOT possible (paths and options differ)"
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

**Server additions.** `--timeout S` (alarm in the child; it outlives exec,
so the -MO fallback is limited too; status 14 is not retried), `--stderr`
(OUT.err), a fallback is a job in a slot, not a wait in the loop.

**Not possible: one wire cache.** The ratchet compiles
docs/research/.../probes/X/NAME.pl (23423) with `partial` under
PERL_HASH_SEED=0; the probes gate compiles chalk's t/data/audit-probes/NAME.pl
(23594) without `partial`. A wire carries its file's path (every sub's
`file`), so the same probe at two paths is two wires. Sharing would change
what one gate checks.

**Lessons.**
- The installed site_perl SoN.so is the XS every -MO of the gates loads (the
  snapshot's lib is only Perl). The server needs blib/arch first on -I; the
  rest of that XS is the same code (FieldInfo.xs unchanged since 066b0d0e).
- A perl that is not 5.44 on PATH loads blib/arch and dies at once ("Perl API
  version v5.44.0 of FieldInfo.c does not match"): export the PATH.
- Compare wires against a gate's cache with its paths: the ratchet's are
  `.../snap/producer/tools/../docs/...`.

Related: [[a-fork-server-unit-is-not-the-main-program]], [[the-gates-are-one-command]].
