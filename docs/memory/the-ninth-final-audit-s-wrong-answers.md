---
name: the-ninth-final-audit-s-wrong-answers
description: "Ninth final goal audit 2026-12-07 (read-only, run on Opus at the owner's request in place of Fable), heads 64c4445b / ab3a0807f: 165 probes aimed at chalk's lib (ka*), 12 wrong in 2 producer classes, neither in the memory model; S1 `X // ()` in list context is one undef (in chalk's lib: BitAnd/BitOr/BitXor/Complement keys); S2 `(my $t = $s) =~ tr///` with $s in memory writes $s"
metadata:
  type: project
---

Ninth final audit of the memory-model goal (2026-12-07;
docs/research/2026-12-07-memory-model-final-audit-9.md). Producer 64c4445b,
chalk ab3a0807f. No code changed. Small by the owner's ask: 165 hand-written
probes `ka001`-`ka165` aimed at op shapes chalk's lib uses and no probe or
corpus program did. SAME 109, REFUSED 41, LOUD 3, **WRONG 12**. Chalk has
the 152 others as rows (2571de143); the 12 and ka145 are in probes/ka.

- **S1 (6)**: an arm of `//`, `||`, `&&` that pushes nothing gets the
  "defensive" `Constant undef` floor (FromOptree.pm:3550, :3986); in list
  context `()` is the empty list. In chalk's lib: `( $flavor // () )` in the
  `join` of BitAnd/BitOr/BitXor/Complement (ka161). In a loop body the shape is
  refused by name.
- **S2 (6)**: `(my $t = $s) =~ tr///` builds the Transliterate over what the
  sassign left on the stack; with `$s` demoted (a tr on it, `\$s`) that is
  `PadAccess $s`, the producer's spelling of "the slot to write". `$s` is
  written, `$t` is the count. `$store` (:8383) already names `$t`.
- Neither is placement, mem_in, eval edges or loops; the verifier flags 0 of 12.
- LOUD: ka067 an optional parameter of a class method stopped as "another
  arity"; ka073 `$x->$m()` with `$m` from `can`.
- A probe named `class B` does not compile under `-MO=SoN` (B is loaded).
