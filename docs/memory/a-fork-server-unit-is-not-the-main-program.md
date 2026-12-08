---
name: a-fork-server-unit-is-not-the-main-program
description: "Task #39 spike (son-fork-server, 2026-12-08): tools/son-fork-server.pl loads B::SoN once and compiles each file as a `do` unit in a forked child; byte-identical to -MO on 23423/23423 probes, 431/431 corpus, 227/227 chalk (14 chalk diffs were the -I lib path in GAP texts and dl_librefs addresses, which -MO itself does not reproduce). Seven ways a `do` unit differs from -MO's main program, each fixed in the server"
metadata:
  type: project
---

Branch son-fork-server (from perl544 6d622be3). `perl -e1` 2 ms, loading B::SoN
~186 ms: most of a wire is load. The server: `perl tools/son-fork-server.pl
--jobs N -I blib/arch -I lib OPTS`, jobs `FILE<TAB>OUT[<TAB>CWD[<TAB>DIR..]]` on
stdin. Needs the built XS (`perl Makefile.PL && make`): SoN::ForkServer in
FieldInfo.xs. Test: t/son-fork-server-matches-mo.t.

| a `do` unit differs | because | fixed by |
|---|---|---|
| root is leaveeval(lineseq), not leave(enter, ...) | newPROG's eval branch vs op_scope(sawparens(o)) | adopt_unit rebuilds the leave from the same lineseq, renexts the chain |
| the last statement is not void (print `s`, not `v`) | scalarvoid(leaveeval) stops at the root; main does scalarvoid(lineseq). `do` in a void statement is still scalar (scalarvoid makes every require so) | a sentinel `();` appended (or put before an `__END__`/`__DATA__` line), so block_end's voidnonfinal voids every real statement; adopt_unit cuts it out; `do` as a sub's last statement takes the caller's void |
| PL_eval_root at UNITCHECK is a stack address | call_sv(G_EVAL) running the UNITCHECK sets PL_eval_root = its own myop | the root is found from PL_eval_start's op_parent chain |
| the file's last for/while/sub reported the sentinel's file | perl names a statement at its one token of lookahead; a `#line` there had already renamed PL_compiling | the tail is `\n;\n#line 1 "SENTINEL"\n();`: the `;` is the lookahead |
| `__END__` opens no main::DATA, and the lexer closes its handle | toke.c: `!PL_in_eval` for __END__ | main::DATA reopened at the byte the filter counted, :utf8 from the sentinel's hints |
| an empty program has a main | -MO's main is leave(enter, ex-stub, ex-nextstate FILE:lastline), on the chain unpeeped | the sentinel ops nulled into that shape (B::SoN's _compilation_file reads that cop) |
| CHECK/INIT "too late"; `#!perl -w` switches ignored | PL_main_start is set; switches are read for the main script only | PL_main_start = NULL before the `do`, CHECKs run before the compile; a switch line goes to the -MO fallback |

Also matched: `require O` + `B::save_BEGINs` before `use B::SoN` (%INC, the
XS-load hook, begin_av); no key of %main:: made after B::SoN loads (the
UNITCHECK is `sub SoN::ForkServer::UNITCHECK`, the runner is a SoN::ForkServer
sub compiled in `package main`, *main::DATA by name); `$? = 0`, `$0`, `$^C`, -q's
STDOUT; jobs read by sysread (a child's exit must not flush the parent's STDIN).
Anything not adopted (compile errors, exit in BEGIN, a die) is re-run by -MO.

Timing, 4 jobs, nice 19, beside a gate run (load 6-8 on 4 CPUs): 1000 probes in
65 s (15.3 wires/s) against -MO's 164 s (6.1 wires/s); the whole oracle (24081)
in 2434 s, chalk's big modules being the tail.

**Lessons.**
- Diff the optree first (B::Concise on both sides, the server's compile swapped
  for Concise's), then the wire. The wire hid the leaveeval/context/lookahead
  differences behind one symptom each (a GAP, a missing sub marked external).
- An oracle is not always reproducible: Chalk::Bootstrap::Runtime's wire holds
  @DynaLoader::dl_librefs addresses; two -MO runs differ there.
- Paths are on the wire: a probe's own path, the corpus temp dir, the
  producer's lib in a GAP's "at FILE line N", and a probe's `use lib 'ylib'`
  resolves against the cwd. Compare with the oracle's paths and cwd.
- An OUT file is visible while a child writes it: read it after its status line.

Not yet: wiring into tools/wire-verify.pl (its `wire()` per file -> one server
per source, cache tmp+rename kept) and chalk's harnesses; the XS must be
installed or blib/arch put on -I; a fallback blocks the job loop while it runs.

Related: [[preloaded-modules-are-peephole-optimized]], [[the-wire-verifier-and-its-ratchet]].
