---
name: a-module-read-only-from-an-anon-sub-was-not-read
description: "The start-up refusal (B/SoN.pm _start_up_refusal) walked the program's graphs for what it reads of a followed module but did not enter an anon sub passed straight to a call (`subtest x => sub { M::f() }`), so a module with file lexicals read only there was not refused: chalk's precedence-table-named-unary.t printed 5 wrong oks (an empty @NAMED_UNARY). Fixed: the walk follows AnonSub nodes into their bodies"
metadata:
  type: project
---

Found compiling chalk's t/** (2026-12-12). The test's only calls into
Chalk::Grammar::Perl::PrecedenceTable sit in `subtest` closures, so `%reads`
never named the module, and its file-level `my @NAMED_UNARY = qw(...)` (not on
the wire) was silently empty: every `is_named_unary` was false.

**Why:** a refusal keyed on "what the program reads" is only as good as the
reachability walk under it; an anon sub stored in a variable was reached, one
passed as an argument was not.

**How to apply:** when a refusal depends on reachability, test each way code
becomes reachable (stored, passed, returned), not one. Test:
t/a-module-start-up-beyond-plain-data-is-refused.t (`run(sub { ... })` case).
The test now refuses by name (GAP: ... padav); lowering file-level module code
is blocker 2 of the t/** work.
