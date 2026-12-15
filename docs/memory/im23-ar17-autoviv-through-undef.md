# im23 fixed, ar17 backlogged: autovivification through undef

2026-12-15. The last two LOUD probes of the 2026-11-19 audit.

## im23: fixed (db88727e)
- `$$p = V` with `$p` undef makes a new scalar, as perl does. `_makes_the_scalar` now also takes sassign's last kid as the target.
- The deparser renders the new scalar as `\do { my $v = ... }`, because `\(undef)` is read-only in perl.

## ar17: backlogged (owner decision)
- `sub f { $_[0]{k} = 1 } my $h; f($h)` should leave `$h` a HASH. Chalk instead stops with a named run-time error ("a hash element read through no HASH reference"). The harness counts that as LOUD, but it is never a wrong answer.
- Lifting the ArgsSource exclusion in the element-autovivify block broke 3 producer tests, 12 chalk tests, 4 census cases and 8 probes.
- Why so much: **perl autovivifies on reads too.** `$_[0]{op}` makes the caller's undef variable a hash, so every accessor-style sub gets a write into @_. Then:
  - AliasProof's `args_escape` and the `'P'` effect mark every argument as not private, so callers' variables stop being promoted.
  - Chalk refuses aliased arguments (Subscript, Phi, PadAccess) passed to a sub that writes @_.
  - Chalk refuses a store into @_ with no site in a program with an eval.
- Chalk's own lib uses signatures, so it never needs this write-back. The owner's priority is compiling chalk's t/** over probe parity, so ar17 waits for "aliases as places".
- The lesson: before lowering a write through @_, check whether reads trigger it too. Then count the callers it reaches before running the gates.
