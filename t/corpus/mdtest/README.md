# B::SoN's copy of the corpora

Our own copies of two mdtest corpora: each case is the perl and what perl
says it does.

| directory | copied from |
|-----------|-------------|
| `pvm/`    | pvm `conformance/mdtest` at `50cd3b10` (feat/sub-attribute-01a0de97, 2026-10-03) |
| `chalk/`  | Chalk `t/corpus/mdtest` at `5948f648` (HEAD, 2026-09-29)        |

These are copies, not links: they change here when we change them, and the
round-trip census and its ratchet measure them. The graphs B::SoN makes of
them are not kept here: nothing read them, and they went stale.

ONE LOCAL ADDITION: `pvm/chalk-found-gaps.md` holds seventeen cases reduced from
modules in chalk's lib/ that B::SoN refused or emitted wrongly, and two on
`defined $v ? $v : X` against `$v // X`. They were sent to pvm to place in its
tiers; at the next copy from pvm, replace this file with pvm's versions of
the cases.

FOUR CASES DROPPED, 2026-12-25 (perigrin): `adjacency-12_packages.md`, the two
`use POSIX` cases of `loading.md`, and `A builtin of the topic in a grep`. They
loaded POSIX, Exporter or Scalar::Util, and B::SoN compiles no core module. Do
not bring them back at the next copy from pvm. A CASE'S NUMBER IS ITS POSITION,
so a number written before this day moved: 14-179 are one lower, 181-315 two
lower, 318 and up four lower.

## Each corpus's convention

- `pvm/`: a case is a whole program, translated as written.
- `chalk/`: ```` ```ir ```` is Chalk's own hand-written spec (with its `L:`
  verdict). A case is a fragment, translated as Chalk's harness runs it
  through B::SoN: pragmas and `class` declarations at file scope, the rest
  the body of `sub corpus_case`, whose graph is `main::corpus_case`.

## Keeping them current

To take a newer upstream, copy its committed tree over the directory (for
example `git -C ~/dev/pvm archive <rev> conformance/mdtest | tar -x
--strip-components=2 -C t/corpus/mdtest/pvm`) and update the
table above.
