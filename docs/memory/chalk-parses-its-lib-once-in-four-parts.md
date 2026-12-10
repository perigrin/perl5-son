---
name: chalk-parses-its-lib-once-in-four-parts
description: "Task #39 (2026-12-10): chalk parsed its own lib twice (grammar-conformance 2366 s, recognizes-its-own-source 1035 s); the recognizer pass dropped (FilterComposite PARSE_OK implies Boolean accepts), grammar-conformance split into 4 byte-balanced parts; chalk suite 39 -> 24 min, gates ~1h43 -> ~1h22, verdicts identical"
metadata:
  type: project
---

Producer d0e60522, chalk b7ee07844 (gates mg2). Follows [[one-sweep-for-both-loop-instruments]].

**Dedup.** FilterComposite = Boolean × filters, and filters only reject, so
grammar-conformance's PARSE_OK on a file implies the Boolean recognizer
accepts it. chalk-recognizes-its-own-source.t's lib loop added nothing.
Caveat: a file in grammar-conformance's %SKIP is now recognized nowhere.

**Split.** t/grammar-conformance/harness.pl + part-{1..4}.t; files go
largest-first into the part with the fewest bytes (ConformanceParts.pm);
parts-cover-lib.t checks each file is in exactly one part, max/min ≤ 1.1.
SLOW in gates.sh matches the parts so they start first.

**mg2 against mg1.** chalk suite 39m26 -> 23m47 (CPU 7248 -> 5697 s),
producer 24m42 -> 22m45, probes 37 -> 34, ratchet 34 -> 32; sequential
path ~1h22. Probes WRONG 0, changed 0; census 426/0/0; corpus 222.

**Next CPU.** producer pre-scan-agrees 1346 s; chalk wire-verify 365,
son-compare 287. Parts are byte-balanced but not time-balanced (318..640 s).
