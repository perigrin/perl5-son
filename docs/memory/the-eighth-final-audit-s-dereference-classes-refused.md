---
name: the-eighth-final-audit-s-dereference-classes-refused
description: "Audit 8's R1 R2 R20 R24-R27 (branch f8-c/f8-c-c): a deref of a value whose stamp is another kind is refused by the producer (TypeLibrary::deref_dies_of), not lowered; chalk checks an unread pinned whole deref; `$$qr` and `$$undef` made by perl refused; one code value per non-closure anon sub; `%05s` pads with zeros; overloading, a tied lexical read twice, `defined &{EXPR}` refused"
metadata:
  type: project
---

Branch f8-c (producer) / f8-c-c (chalk), 2026-12-04, from the audit 8 heads.

- **R1 (90), producer.** `\@$n`, `f(@$n{a})`, `sprintf "%s", %$n`, `*$n`,
  `\&$n` of a value of another kind: perl dies wherever the deref is made,
  the walk only checked where an element was read. Now the rv2av/rv2hv/rv2sv
  step asks `B::SoN::TypeLibrary::deref_dies_of($sigil, $stamp, $strict)`
  (strict = private bit 2) and refuses by name; rv2gv and `\&$x` likewise.
  `bless` hands on its operand's kind (`_ref_kind_type`). A value of no
  known kind (Unknown/Scalar) is handed on: Carp's `*$_{HASH}`. Chalk's
  stood (unread, pinned) whole `@$r`/`%$r` now runs the whole-deref check.
- **R2 (11).** `$$n` where perl makes the scalar (undef as a call's
  argument, `defined`, `\$$n`) refused in the producer; `$$qr` (perl: the
  pattern's string; chalk's qr is a blessed hash) refused in WireCheck.
- **R20 (8), chalk.** A sub closing over nothing (no cells, no self) is one
  code value: `t2_code_once` caches by wrapper address, as `t2_code_named`.
- **R24 (3), chalk.** `%05s` and `%03c` pad with zeros; `%0*s` refused.
- **R25/R26/R27, producer, fail closed:** a class package with a real
  overload method refuses the program (on the wire, not a die in CHECK,
  which drops the wire); a tied lexical read more than once or captured,
  and a tied aggregate's element taken as a place, refused; `defined &{EXPR}`
  refused. `can("CONST")` finds a constant sub (chalk make_mop).

**Lessons:**
- **A die check at the element read is one place; perl dies at the deref.**
  Ask the kind where the deref op is, from the operand's stamp; a stamp of
  no kind is not a proof.
- **Refuse a program on the wire, never by dying in CHECK.** A die drops
  the wire and the probe goes LOUD-ish, not REFUSED by name.
- **Sweep from a snapshot** (`git archive HEAD`) when editing the
  worktrees meanwhile: a half-edited lib turns a sweep into noise.
- **A stamp's name is not its proof.** `Object` is put on every `X->new`
  and every method's `$self`, whatever they bless: `%$o` of one was refused
  (fab35, vvb107 went SAME -> REFUSED) until Object left the dies list. A
  name's gv may sit under an ex-list (`\&foo` under strict): ask for a
  tree of nulls over a gv, not the first kid.
- **Check where your new rule sits in the dispatch.** The first deref check
  went after the rv2av handlers that return early and never ran.
