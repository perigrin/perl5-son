---
name: t2-runtime-ir-is-a-single-quoted-string
description: "Chalk's Runtime.pm holds its LLVM IR in single-quoted Perl strings: an apostrophe in an IR comment ends the string"
metadata:
  node_type: memory
  type: feedback
  modified: 2026-12-22T00:00:00.000Z
---

lib/Chalk/Target/LLVM/Runtime.pm's prelude and functions are Perl
single-quoted strings. An IR comment like `; perl's undef` ends the string
and the module fails to compile ("syntax error ... near ';'"), which shows
up as every TapDiff test dying in BEGIN, not as an LLVM error.

Write `perl\'s` in IR inserted into Runtime.pm. Draft new functions in a
scratch .ll file, check them with `llvm-as` (stub the %Str/%Slot types and
the t2_* functions they call), then escape the apostrophes when splicing in.
