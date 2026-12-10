# Fourteenth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-10)

Producer worktree `a14-p`, branch `audit-14`, 0c04d3fe (audit 13's W1 fixed). Chalk worktree `a14-c`, branch `audit-14-c`, d579b178b. No code was changed. The commits are this file, the 63 WRONG probes in `docs/research/son-ir-audit-2026-11-19/probes/kf/` with the sweep log, the 9 probes whose wires break a verifier rule in `probes/kf/unverified/`, one README paragraph and one memory note here; and in chalk the other 245 probes as `t/data/audit-probes/kf*.pl` with their `BASELINE.tsv` rows and a comment naming the 63. It follows the thirteen final audits; read `2026-12-10-memory-model-final-audit-13.md` first.

It is small, as audits 9 to 13 were: 317 hand-written probes, no generator.

## Verdict

**W1's fix holds for the ops it names, and is one op and one walker short. 317 new probes found 63 silent wrong answers in three classes, all at a `my` foreach (or map) alias over a list that is not a place -- the shape W1 was:**

- **X1 (23): a 4-argument or lvalue `substr` through such an iterator** (a hash or hash-ref slice, a class field, `do { $x }`, `(@a, @b)`) writes the iterator and never its item. The write-back hears a bind or an `Assign` to the slot; a `substr` is a `Call` version of the slot, neither.
- **X2 (26): a sub writing `$_[N]` of such an alias** (a call's list, `lc $x`, `$x . ''`, `"$x"`, a class field; also `map` over a call's list, `lc $x` or a hash slice): the write misses the alias, so the body reads the old value. The wire aliases the iterator by `Ref [Subscript [list, i]]`; chalk hands the sub an element of a list made again for the argument.
- **X3 (14): an `s///` in a conditional arm** (`if`, `unless`, `or`, an if-block) **through such an iterator** never reaches the item. The arm is walked by the main walker, whose in-place `s///` binds nothing, so no write-back hook fires.

Seven LOUD probes share X3's shape (a literal in the list, an arm writing the alias): chalk dies on "Modification of a read-only value", because the arm's merge is stored into every item, the literal's too.

- 317 new short programs: SAME 94, REFUSED 153, LOUD 7, WRONG 63 (19.9%). Round 1 (102, W1's neighbours: every in-place op through a `my` iterator over every kind of list that is not a place): 8 wrong (X1 4, X2 3, X3 1). Round 2 (86, those finds' neighbours): 44 wrong. Round 3 (68, the other walkers and list sources): 3 wrong. Round 4 (61, shapes no audit covered, and X1-X3's edges): 8 wrong.
- All 63 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time; the 7 LOUD were LOUD each time. Each of the 317 was run under perl 5.44 with six hash seeds and gave one answer, exit 0, nothing on stderr (three first drafts died in perl on a read-only literal and were replaced before the sweep).
- **The verifier flags none of the 63 WRONG or 7 LOUD wires.** It flags 9 wires (`read-unversioned`, `$_` or `@_`), the 9 the loader refuses by name (L13).

Four short examples:

- `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q') } print "$h{a}$h{b}\n";` prints `abcd` for perl's `QbQd` (X1).
- `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" }` prints `[ab][cd]` for perl's `[ab!][cd!]` (X2).
- `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "@a\n";` prints `ab cd` for perl's `Xb Xd` (X3).
- `my @a = ('ab', 'cd'); my @b = ('ef'); for my $e (@a, @b) { $e =~ s/./X/ unless $e eq 'ef' } print "@a @b\n";` prints `ab cd ef` for perl's `Xb Xd ef` (X3, no literal).

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk d579b178b): `BASELINE.tsv` WRONG 0. With this audit's 245 rows I did not re-run the whole sweep; the 245 re-run alone match their rows. | 63 new wrong answers in 3 classes (section 4). |
| (2) Producer placement is mechanical | **NOT MET on these probes** | W1's ops (`s///`, `tr`, `.=`, `x=`, `++`, chop, chomp, `op=`, list assign, `undef`) through a copied iterator store where perl does, in the loop-body walker. | X1 and X3: a write through a copied iterator that is neither a bind nor an `Assign` to its slot (a `substr` version; an in-place `s///` in an arm) never reaches the item. The write-back hangs on two hooks, not on "the slot was written". |
| (3) Wire v2 | **MET, with a contract gap** | All 308 wires the loader takes verify; the 9 that do not are refused by name. | X2: the wire says the iterator is `${ \ $list[i] }` of a list that is no place; whether that list is one array the call's argument and the loop's reads share is not said, and chalk makes two. |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 317 wires: 9 flagged, the 9 the loader refuses. | The verifier flags none of the 63: every one is threaded; the store is missing or lands in the other copy. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

**A write-back is an observer, and an observer misses the events it does not subscribe to.** The demoted iterator is a copy, and its item is kept in step by two hooks: `ON_DEFINE` (a bind of the slot) and `%ON_SLOT_STORE` (an `Assign` into the slot, in `_place`). Every write that is neither -- a `substr` version, a main-walker `s///` that binds nothing -- writes only the copy. This is the textbook weakness of copy-in/copy-out with event-driven write-back against a real alias (perl's `foreach` is call-by-reference): the alias needs no write-back at all. Audit 13's lesson ("a write-back that listens to binds misses the stores") is true one level further: it also misses the stores that are not `Assign`s.

**Translation validation.** As in audits 6 to 13: the verifier checks memory threading; all three classes thread memory right. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 317; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 317 wires | 9 violations, all `read-unversioned` (`$_` 7, `@_` 2), the 9 the loader refuses (L13); none in a WRONG or LOUD wire |
| second run of all 317 | the same verdicts |
| `SON_NO_PROMOTE=1` on the 63 WRONG and 7 LOUD | 63 WRONG, 7 LOUD |
| chalk's runner on the 245 kept probes (the rows) | each verdict as in the sweep; no "was" |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |
| every `kf*.pl` in chalk has a row and every `kf` row a file | yes |

## 4. New probes

317 programs, `kf001`-`kf317`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `tools/audit-probes.pl` (`AuditProbe::run_all`), 3 jobs. The sweep is `probes/kf/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| round 1: W1's neighbours -- `.=`, `++`, `x=`, chop, chomp (and `local $/`), 4-arg and lvalue `substr`, `vec`, `pos`, `\$e`, a sub writing `$_[0]` or `s///` on it, `op=`, `\|\|=`, `//=`, list assign, `sprintf`, `undef` -- through a `my` iterator over a call, `values`, hash and hash-ref slices, a field, `reverse`, `sort`, `?:`, `do`, a list slice, `keys`, `map`, `grep`, `lc`, `sprintf`, `join`, `split`, mixed lists `kf001`-`kf102` | 102 | 39 | 55 | 0 | 8 |
| round 2: round 1's finds -- `substr` over slices, fields, `?:`, `do`, `lc`; a sub writing `$_[N]` (`.=`, `=`, chop, `++`, twice, through `\$_[0]`, nested, a closure, `&{...}`, a method) over every list kind; `(@a, 'ef')`-style lists with every guard `kf103`-`kf188` | 86 | 14 | 25 | 3 | 44 |
| round 3: map, grep, sort blocks over slices, `values`, calls, `reverse`, mixed lists; `for` over `keys`/`values`, `each`, `while (my $x = shift)`/`pop`; lists from array and hash slices, `values @a`, kv-slices, `?:`, `do`, sub returns (array, slice, `values`, `:lvalue`) `kf189`-`kf256` | 68 | 26 | 36 | 3 | 3 |
| round 4: shapes no audit covered (string ranges, `unpack`, `\(LIST)`, a list rebound in its loop, `(LIST) x 2`, a sort block writing `$a`, captures after an aliased `s///`, closures over a copied iterator, `utf8::upgrade`, `our` iterators over calls), and X1-X3's edges `kf257`-`kf317` | 61 | 15 | 37 | 1 | 8 |
| **all** | **317** | **94** | **153** | **7** | **63** |

Before counting a round-4 shape as new I grepped every earlier probe directory (producer `probes/*`, chalk `t/data/audit-probes`): string ranges, `unpack`, `\(LIST)` lists, list repetition, a sort block writing `$a`, `$1` after an aliased `s///`, `push @s, sub { $e }` and a list rebound in its own loop matched no earlier probe in the forms I grepped (`for my $e ('a' ..`, `for my $e (unpack`, `for my $e (\(`, `for my $e ((f()) x`, `sort { $a =~ s`, `$e =~ /(.)/; $1`, `push @s, sub { $e`, `my $e (@$r) { $r = `). `utf8::upgrade` and `our` iterators over calls had earlier probes in other forms.

153 REFUSED, by name. B::SoN 69 (among them: a written iterator over a list a call returns 12, an item with no place (scope, leave, lslice, repeat, entersub) 13, a body that may reshape its array 7, a call's aliased list 6, `s///` on an element or dereference 4, lvalue `vec` 4, string ranges 3, a reference to the iterator 2, `grep` writing `$_` read as a list 2). The loader 18 (a called sub refused in its module 9; L13 9). Chalk T2 66 (a list perl may alias passed where a sub writes `@_` 25, `PadAccess` 13, a store into a slice's element 5, an array or slice read at no version aliased 5, 4-argument `substr` of a non-`my` 3, `unpack` 2, `utf8::upgrade` 2, and 11 others named once).

### 4.1 The wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| X1 | A 4-argument or lvalue `substr` through a `my` foreach iterator over a list that is not a place: the item is never written. | 23 | producer | yes: a store through an alias is missing | 0 |
| X2 | A sub writing `$_[N]` of a foreach or map alias over a list that is not a place: the alias the body reads does not see it. | 26 | chalk, likely (the wire's contract does not say the list is one array) | yes: a store through `@_` lands in another copy | 0 |
| X3 | An `s///` in a conditional arm through a `my` foreach iterator over a list that is not a place: the item is never written. | 14 | producer | yes: a store through an alias is missing | 0 |

"Side" is where the wire first goes wrong. I read the wires of `kf103`, `kf158`, `kf207`, the minimal X2 and X3 repros below and SAME neighbours, and the producer and chalk code that build and read them.

### 4.2 X1: a `substr` through a copied iterator never reaches its item (23)

```perl
my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q') } print "$h{a}$h{b}\n";   # perl QbQd, chalk abcd
```

The wire of `kf103`: the list is `ArrayLiteral [Slice [a, b, %h]]` (12), not a place, so the iterator is a demoted copy, stored each pass: `Assign [PadAccess $e, Subscript [12, i]]` (34). The `substr` is `Call substr [PadAccess $e (35), 0, 1, Q]` (38), placed, `mem_out` -- a new version of the slot. Nothing stores the slot into `Subscript [12, i]`; the `print` reads `$h{a}`, `$h{b}` at the loop exit's memory, unchanged. Over `@a` (a place: the iterator is its element) and over `f()`/`values` (refused by name) there is no gap; over `.=`, `x=`, `++`, chop through the same slice the item is written (`kf003`, `kf011`, `kf016`, `kf021`: SAME).

The producer code (`lib/SoN/FromOptree.pm`):

- The write-back for a demoted copy is two hooks set around the body walk (`:20439-20442`): `ON_DEFINE` (`$store_at_write`, a bind of the slot) and `%ON_SLOT_STORE` (`$store_item`), which `_place` runs only for an `Assign` whose target is the slot's `PadAccess` (`:964-967`).
- A 4-argument `substr` is a `Call` made a version by `_place` (`:16382-16389`, "a 4-ARG substr is the new memory version of that string"); an lvalue `substr` is the same `Call` (`:13394-13426`). Neither is a bind nor an `Assign`, so neither hook runs.
- The refusal "a written foreach iterator over a list a call returns" (`:20347-20354`) covers a list that is or holds a `Call` (`f()`, `values`, `reverse`), which is why those `substr` probes are REFUSED (`kf029`, `kf032`, `kf033`, `kf036`, kew08, kew09); a slice, a field, `do { $x }` and `(@a, @b)` are not calls.

What reaches it: a `my` iterator over a hash slice, a hash-ref slice (`@$r{...}`, `@{$r}{...}`), a one-key slice, the same slice twice, one or two class fields, `do { $x }`, `(@a, 'ef')` or `(@a, @b)`; 4-argument `substr` (any offset, an empty replacement, an insertion), lvalue `substr` (with and without a length), its return value used; inside `if`, a `for 1` modifier, before or after `.=`/`s///`. A `$_` iterator or a `map` over the same slice is refused by the loader (L13), a `?:` of two `my`s by T2 and `lc $x` by B::SoN, by name; over `$x . ''` (no item) it is SAME.

| probe | program | perl | chalk |
|---|---|---|---|
| kf/kf030 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q'); print "[$e]" } print "[$h{a}$h{b}]\n";` | `[Qb][Qd][QbQd]` | `[Qb][Qd][abcd]` |
| kf/kf031 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { substr($e, 0, 1, 'Q'); print "[$e $n]" } $n } } print P->new->m, "\n";` | `[Qb Qb]Qb` | `[Qb ab]ab` |
| kf/kf034 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 1) = 'Q'; print "[$e]" } print "[$h{a}$h{b}]\n";` | `[aQ][cQ][aQcQ]` | `[aQ][cQ][abcd]` |
| kf/kf035 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { substr($e, 0, 1) = 'Q'; print "[$e $n]" } $n } } print P->new->m, "\n";` | `[Qb Qb]Qb` | `[Qb ab]ab` |
| kf/kf103 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q') } print "[$h{a}$h{b}]\n";` | `[QbQd]` | `[abcd]` |
| kf/kf104 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q'); print "[$h{a}$h{b}]" } print "\n";` | `[Qbcd][QbQd]` | `[abcd][abcd]` |
| kf/kf107 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { my $s = substr($e, 0, 1, 'Q'); print "[$s$e]" } print "[$h{a}$h{b}]\n";` | `[aQb][cQd][QbQd]` | `[aQb][cQd][abcd]` |
| kf/kf108 | `my %h = (a => 'ab'); for my $e (@h{'a'}) { substr($e, 1, 1, 'Q'); print "[$e]" } print "[$h{a}]\n";` | `[aQ][aQ]` | `[aQ][ab]` |
| kf/kf109 | `my $r = { a => 'ab', b => 'cd' }; for my $e (@$r{qw(a b)}) { substr($e, 0, 1, 'Q'); print "[$e]" } print "[$r->{a}$r->{b}]\n";` | `[Qb][Qd][QbQd]` | `[Qb][Qd][abcd]` |
| kf/kf110 | `my $r = { a => 'ab', b => 'cd' }; for my $e (@{$r}{qw(a b)}) { substr($e, 0, 1) = 'Q'; print "[$e]" } print "[$r->{a}$r->{b}]\n";` | `[Qb][Qd][QbQd]` | `[Qb][Qd][abcd]` |
| kf/kf111 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, 'Q'); $e .= '!'; print "[$e]" } print "[$h{a}$h{b}]\n";` | `[Qb!][Qd!][Qb!Qd!]` | `[Qb!][Qd!][abcd]` |
| kf/kf112 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e .= '!'; substr($e, 0, 1, 'Q'); print "[$e]" } print "[$h{a}$h{b}]\n";` | `[Qb!][Qd!][Qb!Qd!]` | `[Qb!][Qd!][abcd]` |
| kf/kf114 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { if (1) { substr($e, 0, 1, 'Q') } } print "[$h{a}$h{b}]\n";` | `[QbQd]` | `[abcd]` |
| kf/kf117 | `my $x = 'ab'; for my $e (do { $x }) { substr($e, 0, 1, 'Q'); print "[$e]" } print "[$x]\n";` | `[Qb][Qb]` | `[Qb][ab]` |
| kf/kf120 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { substr($e, 0, 1, 'Q') } $n } } print P->new->m, "\n";` | `Qb` | `ab` |
| kf/kf121 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { substr($e, 1) = 'QQ'; print "[$n]" } $n } } print P->new->m, "\n";` | `[aQQ]aQQ` | `[ab]ab` |
| kf/kf122 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; field $m = 'cd'; method m { for my $e ($n, $m) { substr($e, 0, 1, 'Q') } "$n$m" } } print P->new->m, "\n";` | `QbQd` | `abcd` |
| kf/kf130 | `my %h = (a => 'abc', b => 'cde'); for my $e (@h{qw(a b)}) { substr($e, 0, 1, ''); print "[$e]" } print "[$h{a}$h{b}]\n";` | `[bc][de][bcde]` | `[bc][de][abccde]` |
| kf/kf131 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, -1, 1, 'Q'); print "[$e]" } print "[$h{a}$h{b}]\n";` | `[aQ][cQ][aQcQ]` | `[aQ][cQ][abcd]` |
| kf/kf132 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { substr($e, 0, 0, 'Q') for 1; print "[$e]" } print "[$h{a}$h{b}]\n";` | `[Qab][Qcd][QabQcd]` | `[ab][cd][abcd]` |
| kf/kf290 | `my %h = (a => 'ab'); for my $e (@h{qw(a)}, @h{qw(a)}) { substr($e, 0, 1, 'Q') } print "[$h{a}]\n";` | `[Qb]` | `[ab]` |
| kf/kf303 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { substr($e, 0, 1, 'Q') unless $e eq 'ef' } print "[@a]\n";` | `[Qb Qd]` | `[ab cd]` |
| kf/kf314 | `my @a = ('ab', 'cd'); my @b = ('ef'); for my $e (@a, @b) { substr($e, 0, 1, 'Q') } print "[@a @b]\n";` | `[Qb Qd Qf]` | `[ab cd ef]` |

### 4.3 X2: a sub writing `$_[N]` of a copied alias misses it (26)

```perl
sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" }   # perl [ab!][cd!], chalk [ab][cd]
```

The wire (one item, `f()` returning `('ab')`): the list is `ArrayLiteral [Call f]` (6). The body never writes `$e` by name, a sub gets it, so B::SoN aliases the iterator by reference: `Ref [Subscript [6, i]]` (22, the `Subscript` 19 has no memory and no `place`), pinned where the pass begins; `g` gets `PostfixDeref [22]` (23) as its argument; the `print` reads `PostfixDeref [22]` at the call's memory (27). The wire says: the call writes through the reference, and the read after it reads through the same reference. Chalk prints the value before the call.

In chalk (`lib/Chalk/Target/LLVM/Builder/Calls.pm`), the argument `PostfixDeref` is replaced by its `alias_element` (`:800`), the `Subscript [6, i]`; an element of an unnamed `ArrayLiteral` stamped `Array` is taken from `alias_list` of that list (`:824`), which for a static list is `args_array` of its inputs (`:918`, `:615-626`): a new argument array, built from the call's list again for this call. The loop reads `$e` through the `Ref` it made from its own list (`value` of node 6). The callee writes an element of the one; the body reads the other. The `T2` refusal for an aliased `PostfixDeref` argument (`:836`, "an argument perl aliases (PostfixDeref) passed where a sub writes @_", which `my $r = \$x; g($$r)` gets) is not reached: `alias_element` turned the argument into a `Subscript` first. I did not read the emitted LLVM; the two-list reading is from the code path and from the field case, where the field (built by its own `ElvH`) is written and the iterator is not (`kf059`: `[ab ab!]` for perl's `[ab! ab!]`).

The map form (`map { g($_); $_ } f()`, `kf207`) is the same pair seen from the other side: the argument is `Subscript [7, i]` with `place` (33), the read after it `Subscript [7, i]` at the call's memory (35); the list is stamped `List`, so the argument's array is `array_of` the list made for writing (`:824`). Over a hash slice (`kf206`) the map's output is right and the hash is not written.

The producer side (`lib/SoN/FromOptree.pm:19972-19988`, `:20177-20206`): a list a call made is aliased by reference when a call may get the iterator (`_iterator_call_values`). That is a sound wire if the list is one array; the wire does not say whether an unnamed `ArrayLiteral` read by a `Subscript` with no memory is one array or a value each reader may rebuild.

What reaches it: a `my` or `$_` foreach iterator, or a map's `$_`, over a call's list, `lc $x`, `$x . ''`, `"$x"`, a class field (one), a hash slice (map only); the sub writes `$_[0]` or `$_[1]` by `.=`, `=`, `++`, through `my $r = \$_[0]`, or by calling another sub with `$_[0]`; called by name, through a code ref, an anonymous sub, `&{...}`, `main::g` from a method; once, twice, under `if`; read after by `print`, `length`, `.=` into another variable. Over `@a`, `values %h`, a hash slice and `reverse @a` (foreach, `kf142`, `kf161`-`kf163`) it is SAME, and so is a field never read through the iterator after the call (`kf157`); `?:` is refused by T2; `$self->g($e)` is refused by T2 by name; `s///` or `chop` on `$_[0]` is refused in the callee.

| probe | program | perl | chalk |
|---|---|---|---|
| kf/kf053 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf059 | `use v5.42; use experimental 'class'; sub g { $_[0] .= '!' } class P { field $n = 'ab'; method m { for my $e ($n) { main::g($e); print "[$e $n]" } $n } } print P->new->m, "\n";` | `[ab! ab!]ab!` | `[ab ab!]ab!` |
| kf/kf060 | `sub g { my $r = \$_[0]; $$r .= '!' } sub f { return ('ab') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[ab!]` | `[ab]` |
| kf/kf134 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } my $t = ''; for my $e (f()) { g($e); $t .= $e } print "[$t]\n";` | `[ab!cd!]` | `[abcd]` |
| kf/kf135 | `sub g { $_[0] = 'z' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[z][z]` | `[ab][cd]` |
| kf/kf137 | `sub g { $_[0]++ } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[ac][ce]` | `[ab][cd]` |
| kf/kf138 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for (f()) { g($_); print "[$_]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf139 | `sub g { $_[0] .= '!' } my $x = 'ab'; for my $e (lc $x) { g($e); print "[$e $x]" } print "\n";` | `[ab! ab]` | `[ab ab]` |
| kf/kf140 | `sub g { $_[0] .= '!' } my $x = 'ab'; for my $e ($x . '') { g($e); print "[$e $x]" } print "\n";` | `[ab! ab]` | `[ab ab]` |
| kf/kf141 | `sub g { $_[0] .= '!' } my $x = 'ab'; for my $e ("$x") { g($e); print "[$e $x]" } print "\n";` | `[ab! ab]` | `[ab ab]` |
| kf/kf145 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); g($e); print "[$e]" } print "\n";` | `[ab!!][cd!!]` | `[ab][cd]` |
| kf/kf146 | `sub g { $_[0] .= '!'; return 1 } sub f { return ('ab', 'cd') } for my $e (f()) { my $r = g($e); print "[$r$e]" } print "\n";` | `[1ab!][1cd!]` | `[1ab][1cd]` |
| kf/kf147 | `sub g { $_[1] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g(1, $e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf151 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e) if $e =~ /a/; print "[$e]" } print "\n";` | `[ab!][cd]` | `[ab][cd]` |
| kf/kf152 | `sub g { $_[0] .= '!' } sub f { return ('ab') } for my $e (f()) { g($e); print length($e), "\n" }` | `3` | `2` |
| kf/kf153 | `sub h { $_[0] .= '?' } sub g { h($_[0]) } sub f { return ('ab') } for my $e (f()) { g($e); print "[$e]\n" }` | `[ab?]` | `[ab]` |
| kf/kf154 | `sub f { return ('ab', 'cd') } my $g = sub { $_[0] .= '!' }; for my $e (f()) { $g->($e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf155 | `sub f { return ('ab', 'cd') } for my $e (f()) { (sub { $_[0] .= '!' })->($e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf156 | `sub f { return ('ab', 'cd') } for my $e (f()) { &{sub { $_[0] .= '!' }}($e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf158 | `use v5.42; use experimental 'class'; sub g { $_[0] .= '!' } class P { field $n = 'ab'; method m { for my $e ($n) { main::g($e); print "[$e]" } } } P->new->m; print "\n";` | `[ab!]` | `[ab]` |
| kf/kf159 | `use v5.42; use experimental 'class'; sub g { $_[0] = 'z' } class P { field $n = 'ab'; method m { for my $e ($n) { main::g($e); print "[$e $n]" } } } P->new->m; print "\n";` | `[z z]` | `[ab z]` |
| kf/kf166 | `sub g { my $r = \$_[0]; $$r .= '!' } sub f { return ('ab', 'cd') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[ab!][cd!]` | `[ab][cd]` |
| kf/kf169 | `sub g { my $r = \$_[0]; $$r = 'z' } sub f { return ('ab') } for my $e (f()) { g($e); print "[$e]" } print "\n";` | `[z]` | `[ab]` |
| kf/kf206 | `sub g { $_[0] .= '!' } my %h = (a => 'ab', b => 'cd'); my @o = map { g($_); $_ } @h{qw(a b)}; print "[@o][$h{a}$h{b}]\n";` | `[ab! cd!][ab!cd!]` | `[ab! cd!][abcd]` |
| kf/kf207 | `sub g { $_[0] .= '!' } sub f { return ('ab', 'cd') } my @o = map { g($_); $_ } f(); print "[@o]\n";` | `[ab! cd!]` | `[ab cd]` |
| kf/kf310 | `sub g { $_[0] .= '!' } my $x = 'ab'; my @o = map { g($_); $_ } lc $x; print "[@o][$x]\n";` | `[ab!][ab]` | `[ab][ab]` |

### 4.4 X3: an `s///` in an arm through a copied iterator never reaches its item (14)

```perl
my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "@a\n";   # perl Xb Xd, chalk ab cd
```

The wire: the list is `ArrayLiteral [ArrayLiteral @a (8), Constant ef]` (10), not a place; the iterator is a demoted copy (`Assign [PadAccess $e, Subscript [10, i]]`, 30). In the arm, `RegexSubst [PadAccess $e (31)]` (37), pinned, `mem_out`; then the arm's `Region` and a memory `Phi` (39). No store into `Subscript [10, i]`, and no read of the slot after the `s///`. `@a` is never in memory: the `print` joins its constants (21). Unconditional, the same `s///` over `(@a, lc $x)` or `(@a, @b)` is SAME (`kf178`, `kf180`); `.=` or chop in the same arm over `(@a, @b)` is SAME (scratch checks, not probes); `tr` in the same arm is refused by name ("a loop body writes its iterator ... where its ops do not show it").

The producer code (`lib/SoN/FromOptree.pm`): an arm's statements are walked by the main walker, where an in-place `s///` binds nothing (`:28029-28031`, `$sim->define(...) unless $in_place`; audit 13's `:27987` "NOT FOR A PAD SUBJECT"). The loop-body walker's `s///` binds `_slot_now` (`:22104-22106`), which runs `ON_DEFINE` and stores the item (W1's fix); the main walker's makes no bind and no `Assign`, so neither write-back hook (`:20439-20442`, `:964-967`) runs. W1's fix (0c04d3fe) changed the bind in the loop-body walker and `tr` in both; the main walker's `s///` was left binding nothing, which is right for a plain `my` and loses the item for a copied iterator.

What reaches it: `s///` under `unless`, `if`, `or`, an `if { }` block or an `if/else` with an `s///` in each arm; a `my` iterator over `(@a, 'ef')`, `('ef', @a)`, `(values %h, 'ef')`, `(@a[0, 1], 'ef')`, `(($c ? @a : ()), 'ef')`, `(@a, @b)`, a hash slice, a class field; read inside the pass (`$a[0]`) or after it.

| probe | program | perl | chalk |
|---|---|---|---|
| kf/kf100 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef'; print "[$e]" } print "[@a]\n";` | `[Xb][Xd][ef][Xb Xd]` | `[Xb][Xd][ef][ab cd]` |
| kf/kf171 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "[@a]\n";` | `[Xb Xd]` | `[ab cd]` |
| kf/kf174 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { if ($e ne 'ef') { $e =~ s/./X/ } print "[$e]" } print "[@a]\n";` | `[Xb][Xd][ef][Xb Xd]` | `[Xb][Xd][ef][ab cd]` |
| kf/kf175 | `my @a = ('ab', 'cd'); for my $e ('ef', @a) { $e =~ s/./X/ unless $e eq 'ef'; print "[$e]" } print "[@a]\n";` | `[ef][Xb][Xd][Xb Xd]` | `[ef][Xb][Xd][ab cd]` |
| kf/kf181 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ if $e ne 'ef' } print "[@a]\n";` | `[Xb Xd]` | `[ab cd]` |
| kf/kf182 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e eq 'ef' or $e =~ s/./X/ } print "[@a]\n";` | `[Xb Xd]` | `[ab cd]` |
| kf/kf185 | `my %h = (a => 'ab'); for my $e (values %h, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "[$h{a}]\n";` | `[Xb]` | `[ab]` |
| kf/kf186 | `my @a = ('ab', 'cd'); for my $e (@a[0, 1], 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "[@a]\n";` | `[Xb Xd]` | `[ab cd]` |
| kf/kf187 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef'; print "[$e $a[0]]" } print "\n";` | `[Xb Xb][Xd Xb][ef Xb]` | `[Xb ab][Xd ab][ef ab]` |
| kf/kf243 | `my @a = ('ab'); my $c = 1; for my $e (($c ? @a : ()), 'ef') { $e =~ s/./X/ unless $e eq 'ef' } print "[@a]\n";` | `[Xb]` | `[ab]` |
| kf/kf302 | `my @a = ('ab', 'cd'); for my $e (@a, 'ef') { $e =~ s/./X/ unless $e eq 'ef' } my @b = @a; print "[@b]\n";` | `[Xb Xd]` | `[ab cd]` |
| kf/kf315 | `my @a = ('ab', 'cd'); my @b = ('ef'); for my $e (@a, @b) { $e =~ s/./X/ unless $e eq 'ef' } print "[@a @b]\n";` | `[Xb Xd ef]` | `[ab cd ef]` |
| kf/kf316 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/ if $e =~ /a/ } print "[$h{a}$h{b}]\n";` | `[Xbcd]` | `[abcd]` |
| kf/kf317 | `use v5.42; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { $e =~ s/a/A/ if $e =~ /a/ } $n } } print P->new->m, "\n";` | `Ab` | `ab` |

### 4.5 The LOUD probes (7)

`kf172`, `kf183`, `kf184`, `kf197`, `kf198`, `kf199`, `kf297`: a foreach, map or grep over `(@a, 'ef')` or `(@a, undef)` whose body writes the alias in an arm the literal's pass skips (`.=`, chop, `s///` by `$_`, a `grep` test). Chalk stops with "Modification of a read-only value attempted"; perl never writes the literal. The wire of `my @a = ('ab'); for my $e (@a, 'ef') { $e .= '!' unless $e eq 'ef' }`: the arm stores `Assign [Subscript [list, i], Concat]` (38); after the arm's `Region`, `Assign [Subscript [list, i], Phi [old, new]]` (42) stores the merge into the item on every pass, the literal's too. That second store is the foreach's `ON_DEFINE` (`$store_at_write`, `FromOptree.pm:20405-20437`) answering the merge's bind of the iterator. Producer, loud. With `(@a, @b)` in place of the literal, `.=` and chop in the arm are SAME (scratch checks) (the extra store writes the value back unchanged).

### 4.6 Does any WRONG touch the memory model?

All three are on the memory chain: a store through an alias. X1 and X3 are a missing store (the producer's write-back does not hear the write); X2 is a store into a second copy of the list (chalk builds the argument's array again). In none is a store misplaced or misthreaded, which is why the verifier passes all 63.

## 5. Recommendations, ranked

1. **X1 and X3: make the copied iterator's write-back follow every write of its slot, not two kinds of event.** Either `_place` hands `%ON_SLOT_STORE` every version of the slot (a `Call substr`, a pinned `RegexSubst`/`Transliterate` over the slot), storing the slot read after it (`_slot_now`) into the item; or the main walker's in-place `s///` binds `_slot_now` as the loop-body walker's now does (`:28029-28031` against `:22104-22106`). Better still, retire the copy where the list's items are places (a slice, a field, `(@a, @b)`): the iterator is the element, as over `@a`, and no write-back is needed. Probe every in-place op (`substr` 4-arg and lvalue, `s///`, `tr`, `vec`, `pos`, chop, chomp) at statement level and in each arm form, over each list kind, reading the item inside the pass and after it.
2. **X2: one list, one array.** Chalk's argument path (`Calls.pm:800`, `:824`, `:918`) should alias the element of the list the loop iterates (its `value`, the one the `Ref` points into), or refuse by name, as it does for a `PostfixDeref` it cannot place (`:836`). The wire contract should say whether an unnamed `ArrayLiteral` read through `Subscript` with no memory is one array its readers share.
3. **The LOUD seven**: store the merge of an arm into the item only on the arm that wrote it (or skip the store when the merge is the old value), so a literal item is never written.
4. Audit 13's still-open items stand (`splice` refused by T2; `kb017`, `kb019`, `ka073`, `kb211`, `kb208`). A `$_` iterator over a slice written in the body is refused by the loader (L13, 9 here).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet, chalk's `wire-verify.t` and `audit-probes.t` over the whole set, nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over.
- Whether chalk's own lib has an X1, X2 or X3 shape was not scanned.
- X2's chalk root is read from the code path, not from the emitted LLVM.
- The 317 were not run at older heads; whether X1 and X3 predate W1's fix is not known (X3's main-walker `s///` never bound; before the fix the loop-body bind stored the count, so these probes were W1 or worse).
- The probes are hand-written. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
