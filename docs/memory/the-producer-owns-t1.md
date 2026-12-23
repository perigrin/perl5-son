---
name: the-producer-owns-t1
description: "Owner's ruling: the producer (B::SoN) owns T1; chalk's loader only inflates a valid T1; optimizations run after the loader, before T2"
metadata:
  node_type: memory
  type: project
  modified: 2026-12-22T00:00:00.000Z
---

Ruled by perigrin, 2026-12-22: "The producer owns T1, the loader is
responsible for inflating a valid T1." Also: "The producer should be
effectively building all of T1 and serializing that", and "Translate only what
the test calls sounds like DCE and GCM".

And, same day: "Nothing B::SoN builds should be refused since it's already been
built in the optree." perl compiled it, so the optree says what it does: every
GAP in B::SoN is unfinished work in B::SoN or a thing the wire cannot say yet,
never a verdict on the program. (381 distinct GAP messages that day.) Until one
is filled its refusal stays: taking the die out alone gives a wrong answer.

What I take to follow from it (my reading, not the owner's words):

- Producer: builds and types the whole program. It does not skip subs the
  program never calls; that is DCE. A slow producer is made fast, not made to
  do less.
- Loader: wire -> graphs, and nothing decided. A wire that is not a valid T1 is
  a malformed wire, a hard error, not a GAP. It does not type, prune or refuse
  by reach.
- Between the loader and T2: optimization passes (DCE, dead Phis, no-op
  conversions).
- A sub the producer refuses is a hole in T1. "Not lowered" is T2's to say.
  See [a T2 difficulty is not a T1 refusal](a-t2-difficulty-is-not-a-t1-refusal.md).

Where the code differs on that date: chalk's from_json finds and prunes
unreached subs, refuses by reach, copies subs per context, and calls
Chalk::IR::Analysis, which types the graphs again.

Two chalk plans to read with this: 2026-11-13-the-loader-only-loads.md agrees;
2026-08-29-t1-and-bson-are-one-engine.md has chalk keep an adapted copy of the
producer's typing engine, which this supersedes.

Also ruled 2026-12-22 (the owner's words):

- "my goal currently is to get T1 complete and correct": producer work comes
  before T2 work. T2 needs only a named refusal where it would otherwise be
  silently wrong.
- "Changing a call after it's built is fine … we have more information after
  it's built than we did when it was built", "just a graph rewrite like a
  peephole optimization": build what is there, revise the graph when a later
  fact (a `local`, a store) arrives, in place of a whole-program question asked
  first ("way too much whole program analysis here").
- A refused sub matters even where nothing calls it, "because perl parses all
  of them".
- `my $x = ... if COND` "shouldn't exist in Chalk code. This isn't well defined
  behavior in perl."
- The wire's `AliasList` may hold any list perl aliases (sort, reverse, values,
  grep), not only an array.
- Ruled 2026-12-23: "Everything in Chalk should compile clean because it
  compiles clean in perl", and "T2 may refuse to lower it but it appears in the
  graph". A producer GAP that drops a sub is a T1 bug, never an accepted
  answer: a test for it stays red, it is not rewritten to expect the refusal.
- Ruled 2026-12-23: finish T1 in Perl, then port the whole producer to XS (not
  before: T1 still changes). The Perl producer is the port's answer key: the
  same wire, byte for byte. Speed work on the Perl one stops here; no line
  holds over 4% of the big file's time.
- Ruled 2026-12-23: a followed module's start-up is its CODE in T1, not a
  snapshot of its values. `use Foo` is `require Foo` (the file's own graph,
  appended where the use stands) and then `Foo->import`: "We don't want to run
  Foo->import at compile time but we *do* want to run it early in the execution
  graph"; "It should get GCMed to the front of the IR graph". Both have
  effects, so they are first by their control and memory edges, which GCM
  keeps; it does not order effects itself. perl frees a file's optree after it
  runs: an XS hook on leaveeval takes a reference to it first.
- Ruled 2026-12-23: "Variables should all work the same way I think with
  different storage locations/environments based on their declarators". An
  operator asks one place where a variable lives (`my`, captured, shared,
  `state`, `field`, `our`) and reads or stores there; it has no arm of its own
  per kind. `our $v ||= 0` was dropped while `my $v ||= 0` worked because
  `_handle_logassign` had one arm per kind and none for a package variable.
- Ruled 2026-12-23, of chalk: "Nothing in chalk should be using exporter …
  everything should be a class and method". No Carp either: one `croak` was the
  only use. A module's offer is a class method, called on the class.

## 2026-12-23: order of work, and what counts

- "Once we have T1 complete then let's focus on t2 lowering": T1 first, then T2 lowering, then the XS port.
- "Scalar::Util and POSIX are neither one chalk or a pragma": their own files' GAPs are not worth effort. A
  producer test that `use`s one ignores the notice about that module's file, and nothing else.
- "Why doesn't \ connote a type?" It does. `\$x` is a ScalarRef whatever `$x` holds: the PLACE a backslash takes
  types the reference (NodeFactory::_reference_type), when it is built. Deriving it from the value found there
  left `\$x` untyped, and a loop that carried one was dropped.

**How to apply:** when counting dropped subs, filter stderr for `GAP|dropped|skipped|INTERNAL`, not `skipped`
alone: a dropped ADJUST block says "dropped", and a narrower filter reported 0 when 1 was left.
- A rule that refuses a loop over a slice is checked by recounting chalk's lib, not by its own tests alone: tightened
  so that any effect that MAY reshape a container refused, it passed its tests and dropped `phi_type`'s closure.
- Since a followed module's file is in T1, a program that loads POSIX is refused by T2 by name ("a require of
  XSLoader.pm, not compiled in"; a stash read, "a require of what is not known to be loaded"). T1 is right, and
  T2 stays as it is (below). Red on purpose: llvm-a-stash-key-read.t 1-2, llvm-require-and-inc.t 4,
  t2-special-hash-inc.t 21, t2-the-stash-is-its-class.t 5-6, t2-reads-a-v2-wire.t 7.
- A chalk run on an unpushed producer needs PERL5LIB=<son>/blib/arch as well as PERL5_SON_LIB=<son>/blib/lib: without
  it the wire comes from the INSTALLED XS (the installed SoN.so), and differs. The gates build their own.
- Before a push that changes what T1 holds, run chalk's `tools/self-host.pl` with no arguments (the files that pass):
  census and corpus-gate do not cover them. T1 holding a module's whole file cost four of twelve, each at a gap T2
  had never been shown (a file's own `my` in a BEGIN block; then `splice`).

## 2026-12-23, later: XS is out; a red test is not old until its answer is checked

- "POSIX isn't a pragma or builtin"; "XSLoader is right out because it loads XS which isn't currently supported". T2
  refuses both by name and stays so. Census floor 426 -> 423 (three cases load POSIX).
- V16 (`lvalue-ref`) may name an element: `\substr($a[0], 0, 3)`, `\substr($h{k}, 0, 3)`. Approved, "Yes that's
  allowed"; no byte of the wire changes.
- A test that wants a refusal we no longer give is NOT out of date until its program's answer matches perl's, through
  chalk AND through the deparser. Seven closure checks read as stale; the graph was right, but the deparser printed 3
  for perl's 2.
- A refusal's reason goes stale. "A write to a foreach iterator over @_" was refused because a store into @_ did not
  reach the caller; it does now, and the refusal was dropping subs that only looped `for my $s (@$alt)` inside.
- `for my $y (@$x)` WRITES `$x` where it is undef (perl makes it an array, in the caller's scalar over @_).
- Known hole: a closure over a foreach iterator gets a MakeCell of the element's VALUE, a copy, where perl's is the
  element. T2 refuses the cell by name; over @_ the producer refuses. The capture should be a reference to the element.
