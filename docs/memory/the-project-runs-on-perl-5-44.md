# The project runs on perl 5.44 (owner, 2026-12-06)

**Rule:** probes are compared against perl 5.44 (perigrin, 2026-12-06). The
reference perl is the one running the harness (`$^X`); put
`/opt/perl-5.44.0/bin` first on PATH, or call it by path. chalk's
tools/audit-probes.pl refuses any older perl. Tests that name a perl name
`~/.local/share/pvm/versions/5.44.0/bin/perl` (a link to /opt/perl-5.44.0,
whose configured prefix it is). 5.42 notes in this directory are measurements
of 5.42 unless they say otherwise.

## What 5.44 changed for us

- **Signatures.** argcheck + argelem/argdefelem are gone. A signature is
  `multiparam(min..max $a,$b,@rest)` (aux_list: min, max, slurpy sigil, a pad
  slot per positional, 0 for a placeholder, the slurpy's slot) and, per
  default, `null[paramtest(other)[paramstore[EXPR]]]` after it. paramtest's
  private flags are argdefelem's (128 IF_UNDEF, 64 IF_FALSE).
  SoN::FromOptree::_multiparam reads it; multiparam binds each parameter as
  argelem did, paramtest lowers its default as argdefelem's and binds there.
  The wire's signature record is unchanged.
- **Methods.** The invocant is multiparam's first positional, and
  `methstart` follows with OPpSELF_IN_PAD (64). It is still no parameter on
  the wire: indices count from the first declared one.
- **Named parameters** (`:$alpha`, experimental) are not in aux_list; only
  `->string($cv)` shows them. Refused by name.
- **A placeholder with a default** (`$ = g()`) gets an unnamed pad slot (name
  `$`); its default still runs. Under 5.42 the branch default tested the wrong
  index (`@_ > 0` for argument 1): a wrong answer 5.44 does not reach.
- **A method's arity die counts the invocant**: `(got 1; expected at least 2)`
  where 5.42 said `(got 0; expected at least 1)` (chalk t2_arity).
- **"1.0" read once multiplies as an integer.** After `$s * $e` reads
  `$s = "1.0"` (NOK, pIOK), 5.44's `*` takes the IV path and prints
  1000000000000000 where 5.42 kept 1e+15. History-dependent, like the NV read
  as an integer (t2-numeric-forms-deviate-only-when-exact.t case 2). T2 keeps
  no such history and prints 1e+15: chalk's t2-numeric-forms test fails its
  case 1. Both prints are the exact value, so it may be a `correct:` deviation
  or a defect to model -- the owner's call, not taken here. No probe hits it.
  DECIDED 2026-12-07: a declared same-value `correct:` deviation; chalk prints
  1e+15 every time ([[an-nv-prints-its-exact-whole-value]]).
- **`for \my @r (LIST)`** carries @r on enteriter and marks its iter
  OPpITER_REFALIAS (8); 5.42 had no slot there and refused it elsewhere. On
  5.44 the walk took it as a plain foreach (T2 happened to refuse, uug16).
  Refused by name at enteriter now.
- **Scalar::Util 1.70** no longer defines export_fail: corpus 180's wire has
  one graph fewer (ratchet corpus #graphs 1067 -> 1066).

## Measured (2026-12-06/07, 5.44, producer 12385d9a, chalk 7660c642)

producer suite 899/0; census ROUNDTRIP 426 DIFFERS 0 LLI_FAIL 0; corpus gate
222; ratchet pass; deparse 429; probes LOUD 80 REFUSED 7762 SAME 15588, WRONG
0, no verdict changed from the 5.42 baseline (BASELINE.tsv re-recorded on
5.44: five REFUSED reasons moved -- uug16 for the refalias foreach, four from
producer drift since the old recording, the same under 5.42); chalk suite 1 failing (the
numeric-forms case above).

## Setup

YAML::PP and Module::Build installed into 5.44 with cpanm from www.cpan.org
(tools/cloud-setup.sh's recipe); SoN's XS built and `make install`ed with 5.44.
