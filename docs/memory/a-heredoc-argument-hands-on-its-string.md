---
name: a-heredoc-argument-hands-on-its-string
description: "_handed_on_leaves took `scalar`'s first kid as its operand, but an interpolated heredoc argument is scalar(ex-pushmark, multiconcat): the leaf became the ex-pushmark (`null`), which an unknown callee 'may store', so `croak << \"HERE\"` in File::Temp::_wrap_file_spec_tmpdir refused the sub (blocker 1, 18 sampled chalk t/ files). Fixed: skip a pushmark / kidless null"
metadata:
  type: project
---

Found compiling chalk's t/** (2026-12-12). A plain `"x $t"` argument is a
bare multiconcat; the heredoc form gets a `scalar` wrapper whose first kid is
an ex-pushmark.

**Why:** "the operand is ->first" holds for most unops, not for ones perl
gives a pushmark (scalar over a heredoc, list-ish ops).

**How to apply:** when a refusal names a `null` leaf, check for an operand
taken as ->first past a pushmark. Test: t/a-heredoc-argument-hands-on-its-string.t.
