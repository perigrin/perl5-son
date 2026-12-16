# bless and method dispatch

The classic object system: a reference plus a string, and the four ops
perl uses to find a method on the result.

**Tier 11 oo.** Introduces `anonhash`, `bless`, `emptyavhv`, `isa`,
`method`, `method_named`, `method_super`, `methstart`, `stub`,
`tie`, `tied`. Depends on 08_references.

What this tier adds is how the callee is found; the `entersub` and
`leavesub` that surround every call below are tier 07's. A bare
`package` statement emits NO runtime op, so these cases can name
packages without borrowing tier 12's `use`.

Cases print `ref $o` rather than the object itself: printing an object
gives `Foo=HASH(0x55d3...)`, whose address changes every run, where
`ref` gives the stable string the blessing installed. `ref` is tier
08's op.

## bless of an EMPTY anonymous hash

`bless {}, $c` blesses an empty anonymous hash, and the optimiser has a
dedicated op for that case: `emptyavhv`, not `anonhash`. This is the
case that looks simplest and carries the op nobody expects.

Measured, the hash never becomes an `anonhash`:

    6  <0> emptyavhv[t3] s/ANONHASH
    7  <0> padsv[$c:1,3] s
    8  <@> bless sK/2

The populated case below is the same construct with contents in the
braces and emits three different ops. A parser that learns one form
learns nothing about the other.

```perl
my $c = "Foo";
my $o = bless {}, $c;
print ref $o, "\n";
```

```behavior
parses: yes
```

```output
Foo
```

```ir
main::__PROGRAM__: {start: 0, returns: [9], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [HashLiteral, ~, ~, 0, HashRef], # 2
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 3
  [MemStart], # 4
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [2, 3], 2, Unknown, 4, true], # 5
  [RefType, ~, [5], ~, Str, 5], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [Print, ~, [6, 7], 5, "Maybe[Boolean]"], # 8
  [Return, {implicit: true}, [1], 8, ~, 5]]} # 9
```

## bless of a POPULATED anonymous hash

`bless { %a }, $c` builds a real anonymous hash first. Measured, with
no `emptyavhv` anywhere:

    d  <0> pushmark s
    e  <0> padhv[%a:1,4] l
    f  <@> anonhash sK*/1
    g  <0> padsv[$c:2,4] s
    h  <@> bless sK/2

The pair with the empty case is the point: one construct in the source
-- an anonymous hash handed to `bless` -- compiles to two unrelated op
streams depending on whether the braces are empty, so the corpus has to
carry both or it measures half of `bless`. `%a` is a tier 02 hash and
`aassign`, `padhv` are tier 02's ops; what this case introduces is
`anonhash` and the `bless` around it.

```perl
my %a = (n => 1);
my $c = "Foo";
my $o = bless { %a }, $c;
print ref $o, "\n";
```

```behavior
parses: yes
```

```output
Foo
```

```ir
main::__PROGRAM__: {start: 0, returns: [12], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [Constant, {const_type: string, value: "n"}, ~, ~, Str], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [HashLiteral, {sigil: "%", symbol: a}, [2, 3], ~, Hash], # 4
  [HashLiteral, ~, [4], 0, HashRef], # 5
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 6
  [MemStart], # 7
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [5, 6], 5, Unknown, 7, true], # 8
  [RefType, ~, [8], ~, Str, 8], # 9
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 10
  [Print, ~, [9, 10], 8, "Maybe[Boolean]"], # 11
  [Return, {implicit: true}, [1], 11, ~, 8]]} # 12
```

## A method name written out

`$o->hi`, with the method name written out, resolves the name at
compile time:

    b  <.> method_named[PV "hi"] l
    c  <1> entersub[t3] lKRS/TARG

This is the spelling everyone measures, and measuring only it would
miss the dynamic and SUPER cases, which are different ops for what a
reader calls the same construct.

THE TOKEN FACT, and why the direct spelling needs one as much as the
indirect one does. The indirect case below declares that `new Foo`
holds NO arrow, which is the only place indirect object notation is
visible at all -- both spellings emit the same four ops. But a negative
alone is satisfied VACUOUSLY by a lexer that never emits `->`: one that
folded the arrow into the word beside it, or dropped it as trivia,
passes the indirect claim perfectly while getting every direct call in
this tier wrong. This is the matching positive, and the pair is what
makes either falsifiable. ONE arrow, not "at least one", which is why
this case carries the claim rather than the adjacency body: that body
makes four arrow calls and could only say something vaguer.

```perl
package Foo;
sub hi { return "hi" }
package main;
my $o = bless {}, "Foo";
print $o->hi, "\n";
```

```behavior
parses: yes
```

```output
hi
```

```tokens
one operator whose text is "->"
```

```ir
Foo::hi: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: hi}, ~, ~, Str], # 1
  [MemStart], # 2
  [Return, ~, [1], 0, ~, 2]]} # 3
main::__PROGRAM__: {start: 0, returns: [10], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [HashLiteral, ~, ~, 0, HashRef], # 2
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 3
  [MemStart], # 4
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [2, 3], 2, Unknown, 4, true], # 5
  [Call, {class_name: Foo, dispatch_kind: method, file: "/tmp/ucZOh245UI/case.pl", line: 5, name: hi, package: main, param_names: [], want: list}, [5], 5, Str, 5, true], # 6
  [Coerce, {from_repr: Unknown, to_repr: Str}, [6], ~, Str], # 7
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 8
  [Print, ~, [7, 8], 6, "Maybe[Boolean]"], # 9
  [Return, {implicit: true}, [1], 9, ~, 6]]} # 10
```

## A method name in a scalar

`$o->$m`, with the name in a variable, is a DIFFERENT op: `method`,
resolved at run time, not `method_named`. The source differs from the
named case by one sigil and the op changes entirely. `method_named`
carries the name as a constant in the op itself; `method` takes it off
the stack, so the `padsv` that supplies it is part of the call rather
than an argument to it:

    d  <0> padsv[$o:3,5] sM
    e  <0> padsv[$m:4,5] s
    f  <.> method lK/1
    g  <1> entersub[t4] lKRS/TARG

```perl
package Foo;
sub hi { return "hi" }
package main;
my $o = bless {}, "Foo";
my $m = "hi";
print $o->$m, "\n";
```

```behavior
parses: yes
```

```output
hi
```

```ir
Foo::hi: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: hi}, ~, ~, Str], # 1
  [MemStart], # 2
  [Return, ~, [1], 0, ~, 2]]} # 3
main::__PROGRAM__: {start: 0, returns: [11], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [HashLiteral, ~, ~, 0, HashRef], # 2
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 3
  [MemStart], # 4
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [2, 3], 2, Unknown, 4, true], # 5
  [Constant, {const_type: string, value: hi}, ~, ~, Str], # 6
  [Call, {dispatch_kind: dynamic_method, name: "", param_names: [], want: list}, [5, 6], 5, Unknown, 5, true], # 7
  [Coerce, {from_repr: Unknown, to_repr: Str}, [7], ~, Str], # 8
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 9
  [Print, ~, [8, 9], 7, "Maybe[Boolean]"], # 10
  [Return, {implicit: true}, [1], 10, ~, 7]]} # 11
```

## SUPER:: dispatch

`$o->SUPER::hi()` is a third dispatch op again: `method_super`, which
starts its search in the CURRENT package's `@ISA` rather than in the
invocant's class:

    i  <.> method_super[PV "hi"] l
    j  <1> entersub[t7] lKRS/TARG

`SUPER::` resolves against the package the call is COMPILED in, not the
one the object is blessed into, which is why this case makes the call
at file scope inside `package Derived;` rather than from inside a
method. Written the usual way -- `sub hi { $_[0]->SUPER::hi() }` -- the
op would sit in the sub's own optree, and `perl -MO=Concise,-exec` with
no sub named dumps the main program alone, so nothing would measure it.
The case is shaped by what can be observed, and says so. `our @ISA =
("Base")` is tier 02's `gv`, `rv2av` and `aassign`.

```perl
package Base;
sub hi { return "base" }
package Derived;
our @ISA = ("Base");
my $o = bless {}, "Derived";
print $o->SUPER::hi(), "\n";
```

```behavior
parses: yes
```

```output
base
```

```ir
Base::hi: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: base}, ~, ~, Str], # 1
  [MemStart], # 2
  [Return, ~, [1], 0, ~, 2]]} # 3
main::__PROGRAM__: {start: 0, returns: [15], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [EntryDef, {package: Derived, sigil: "@", symbol: ISA}, ~, ~, Array], # 2
  [Constant, {const_type: string, value: Base}, ~, ~, Str], # 3
  [ArrayLiteral, {sigil: "@", symbol: "@Derived::ISA"}, [3], ~, Array], # 4
  [PackageMark, {package: Derived}, ~, 0], # 5
  [MemStart], # 6
  [EntryWrite, ~, [2, 4], 5, Unknown, 6, true], # 7
  [HashLiteral, ~, ~, 7, HashRef], # 8
  [Constant, {const_type: string, value: Derived}, ~, ~, Str], # 9
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [8, 9], 8, Unknown, 7, true], # 10
  [Call, {class_name: Derived, dispatch_kind: method, file: "/tmp/ucZOh245UI/case.pl", line: 6, name: Derived::SUPER::hi, package: Derived, param_names: [], want: list}, [10], 10, Unknown, 10, true], # 11
  [Coerce, {from_repr: Unknown, to_repr: Str}, [11], ~, Str], # 12
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 13
  [Print, ~, [12, 13], 11, "Maybe[Boolean]"], # 14
  [Return, {implicit: true}, [1], 14, ~, 11]]} # 15
```

## Indirect object notation: `new Foo`

`new Foo` and `Foo->new` compile to the SAME op stream. Indirect object
notation is a lexing problem, not a compilation one. Both spellings
emit:

    3  <0> pushmark s
    4  <$> const[PV "Foo"] sM/BARE
    5  <.> method_named[PV "new"] s
    6  <1> entersub[t2] sKRS/TARG

Nothing downstream of the lexer can tell them apart, so a corpus that
only checks behaviour or the optree cannot see the difference at all --
the same shape as the `5e-1` case in tier 01, and the reason the format
carries token facts. This is the tier's hard marker, `indirect-new`.

```perl
package Foo;
sub new { my $c = shift; return bless {}, $c }
package main;
my $o = new Foo;
print ref $o, "\n";
```

```behavior
parses: yes
```

```output
Foo
```

```tokens
one word whose text is "bless"
```

```ir
Foo::new: {start: 0, returns: [6], nodes: [
  [Start], # 0
  [ArgsSource, ~, ~, ~, Array], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: shift, param_names: []}, [1], 0, Scalar, 2, true], # 3
  [HashLiteral, ~, ~, 3, HashRef], # 4
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [4, 3], 4, Unknown, 3, true], # 5
  [Return, ~, [5], 5, ~, 5]]} # 6
main::__PROGRAM__: {start: 0, returns: [8], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 2
  [MemStart], # 3
  [Call, {class_name: Foo, dispatch_kind: method, file: "/tmp/ucZOh245UI/case.pl", line: 4, name: new, package: main, param_names: [], want: scalar}, [2], 0, Object, 3, true], # 4
  [RefType, ~, [4], ~, Str, 4], # 5
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 6
  [Print, ~, [5, 6], 4, "Maybe[Boolean]"], # 7
  [Return, {implicit: true}, [1], 7, ~, 4]]} # 8
```

## `isa` is an infix operator, not dispatch

`$o isa Foo` emits a binary `isa` op with no call machinery at all --
no `entersub`, no `method_named` -- where `$o->isa("Foo")` emits both:

    my $infix  = $o isa Foo;      a  <2> isa sK/2
    my $method = $o->isa("Foo");  h  <.> method_named[PV "isa"] s
                                  i  <1> entersub[t5] sKRS/TARG,STRICT

One word, two unrelated parses, and only one of them is this tier's
dispatch machinery. 29 of T1's 986 files use the word and the corpus
named neither spelling; a tier that named only the method spelling
would have named the half that is NOT distinctive.

IT IS FEATURE-GATED, which is the second half of its parse and the
reason this case opens with `use v5.36`. Measured, without the feature
the infix spelling is not a weaker parse but a SYNTAX ERROR, so a lexer
cannot decide what `isa` is from the token alone. Measured under 5.42.0
it is no longer experimental: `use v5.36` with `$o isa Foo` emits no
warning, where `class` still needs a `no warnings` line.

THE FALSE CASE IS WHAT MAKES THE OUTPUT FALSIFYING. `$yes` is 1 and
`$no` is the EMPTY STRING -- perl's false, which interpolates to
nothing -- so the two run together as `1` and the `|` is what proves a
second value was printed at all. A parser that read `isa` as always
true prints `11|`; one that read it as always false prints `|`. Both
wrong readings are one byte from the right one.

`bless {}, $ENV{X} // "Foo"` rather than `Foo->new`, for two reasons:
the `//` keeps the class name a RUNTIME value so nothing folds, and
`Foo->new` would put an ARROW in a source whose whole point is that it
has none. What the facts cannot say is how many `isa`s there are --
there are TWO, and the grammar admits only `one` and `no`.

```perl
use v5.36;
package Foo;
package Bar;
package main;
my $o = bless {}, $ENV{X} // "Foo";
my $yes = $o isa Foo;
my $no = $o isa Bar;
print "$yes$no|\n";
```

```behavior
parses: yes
```

```output
1|
```

```tokens
one word whose text is "main"
one string literal whose text is "\"Foo\""
```

```ir
main::__PROGRAM__: {start: 0, returns: [17], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [HashLiteral, ~, ~, 0, HashRef], # 2
  [EnvRead, {key: X}, ~, ~, Str], # 3
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 4
  [DefinedOr, ~, [3, 4], ~, Str], # 5
  [MemStart], # 6
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [2, 5], 2, Unknown, 6, true], # 7
  [IsaOp, ~, [7, 4], ~, Boolean], # 8
  [Coerce, {from_repr: Boolean, to_repr: Str}, [8], ~, Str], # 9
  [Constant, {const_type: string, value: Bar}, ~, ~, Str], # 10
  [IsaOp, ~, [7, 10], ~, Boolean], # 11
  [Coerce, {from_repr: Boolean, to_repr: Str}, [11], ~, Str], # 12
  [Concat, ~, [9, 12], ~, Str], # 13
  [Constant, {const_type: string, value: "|\n"}, ~, ~, Str], # 14
  [Concat, ~, [13, 14], ~, Str], # 15
  [Print, ~, [15], 7, "Maybe[Boolean]"], # 16
  [Return, {implicit: true}, [1], 16, ~, 7]]} # 17
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.036"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## The `->can(...)->()` chain is two calls

`$o->can("hi")->($o)` is TWO CALLS THROUGH ONE CHAIN, and only the
first is a method call; the second arrow dereferences a code ref.
Measured:

    b  <0> pushmark s
    c  <0> padsv[$o:3,4] sM      <- the ARGUMENT of the second call
    d  <0> pushmark s
    e  <0> padsv[$o:3,4] sM      <- the INVOCANT of the first
    f  <$> const[PV "hi"] sM
    g  <.> method_named[PV "can"] s
    h  <1> entersub[t4] sKRS/TARG    <- the method call
    i  <1> entersub[t5] lKS/TARG     <- the CODE DEREF

TWO `entersub`, ONE `method_named`. That asymmetry is the whole
construct. A parser that read BOTH arrows as method calls emits two
`method_named`; one that read the second arrow as part of the first
call emits one `entersub`. Both are ordinary-looking op streams and
both are wrong. The flags say the same thing again -- `h` is `sKRS`, a
resolved method call, and `i` is `lKS` with no `R`. 132 of T1's 986
files -- 13% -- use `can`, and the construct introduces no op of its
own, which is why it is worth a case rather than a list entry.

THE INVOCANT IS PASSED EXPLICITLY, and that is not stylistic. `can`
returns a bare CODE ref and calling a code ref passes no receiver, so
`$o->can("hi")->()` calls `hi` with an EMPTY `@_`. That is the semantic
content of "only the first is a method call".

The body returns `"called"` and not `"hi"`, which is what makes the
count of ONE string true: written the obvious way the source holds two
strings spelled `"hi"` and the fact reads `got 2, want 1`. Found by the
runner, and recorded because the obvious spelling is the broken one.
What the facts cannot say is that there are exactly TWO arrows, the
construct's defining count; the grammar admits only `one` and `no`.

```perl
package Foo;
sub hi { return "called" }
package main;
my $o = bless {}, $ENV{X} // "Foo";
print $o->can("hi")->($o), "\n";
```

```behavior
parses: yes
```

```output
called
```

```tokens
one string literal whose text is "\"hi\""
one word whose text is "can"
```

```ir
Foo::hi: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: called}, ~, ~, Str], # 1
  [MemStart], # 2
  [Return, ~, [1], 0, ~, 2]]} # 3
main::__PROGRAM__: {start: 0, returns: [17], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [HashLiteral, ~, ~, 0, HashRef], # 2
  [EnvRead, {key: X}, ~, ~, Str], # 3
  [Constant, {const_type: string, value: Foo}, ~, ~, Str], # 4
  [DefinedOr, ~, [3, 4], ~, Str], # 5
  [MemStart], # 6
  [Call, {dispatch_kind: builtin, name: bless, param_names: []}, [2, 5], 2, Unknown, 6, true], # 7
  [LexicalAccess, {sigil: $, symbol: o}, ~, ~, Unknown, 7], # 8
  [Assign, ~, [8, 7], 7, Unknown, 7, true], # 9
  [LexicalAccess, {sigil: $, symbol: o}, ~, ~, Unknown, 9], # 10
  [Constant, {const_type: string, value: hi}, ~, ~, Str], # 11
  [Call, {dispatch_kind: method, file: "/tmp/ucZOh245UI/case.pl", line: 5, name: can, package: main, param_names: [], want: scalar}, [10, 11], 9, Unknown, 9, true], # 12
  [Call, {dispatch_kind: indirect, file: "/tmp/ucZOh245UI/case.pl", line: 5, name: "", package: main, param_names: [], want: list}, [12, 10], 12, Unknown, 12, true], # 13
  [Coerce, {from_repr: Unknown, to_repr: Str}, [13], ~, Str], # 14
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 15
  [Print, ~, [14, 15], 13, "Maybe[Boolean]"], # 16
  [Return, {implicit: true}, [1], 16, ~, 13]]} # 17
```

## A signature's placeholder parameter keeps its place

`($, $phi)` takes two arguments and names the second: called as a class method, the class name fills the placeholder. Found by B::SoN translating chalk's lib/ and running chalk's own suite
against the emitted Perl.

```perl
use v5.36;
package Optimizer { sub collapse ($, $phi) { return "c$phi" } }
print Optimizer->collapse(7), " ", (eval { Optimizer->collapse(); 1 } ? "ran" : "too few"), "\n";
```

```behavior
parses: yes
```

```output
c7 too few
```

```ir
Optimizer::collapse: {start: 0, returns: [6], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: c}, ~, ~, Str], # 1
  [Parameter, {index: 1, name: $phi, sigil: $}, ~, ~, Str], # 2
  [Coerce, {from_repr: Unknown, to_repr: Str}, [2], ~, Str], # 3
  [Concat, ~, [1, 3], ~, Str], # 4
  [MemStart], # 5
  [Return, ~, [4], 0, ~, 5]]} # 6
main::__PROGRAM__: {start: 0, returns: [26], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [Constant, {const_type: string, value: Optimizer}, ~, ~, Str], # 2
  [Constant, {const_type: integer, value: "7"}, ~, ~, Int], # 3
  [MemStart], # 4
  [Call, {class_name: Optimizer, dispatch_kind: method, file: "/tmp/ucZOh245UI/case.pl", line: 3, name: collapse, package: main, param_names: [], want: list}, [2, 3], 0, Str, 4, true], # 5
  [Coerce, {from_repr: Unknown, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: " "}, ~, ~, Str], # 7
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 8
  [EntryDef, {package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 5], # 9
  [Constant, {const_type: string, value: ""}, ~, ~, Str], # 10
  [EntryWrite, ~, [9, 10], 5, Unknown, 5, true], # 11
  [Call, {class_name: Optimizer, dispatch_kind: method, eval_id: 1, file: "/tmp/ucZOh245UI/case.pl", line: 3, name: collapse, package: main, param_names: [], want: void}, [2], 11, Str, 11, true], # 12
  [EntryDef, {package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 12], # 13
  [EntryWrite, ~, [13, 10], 12, Unknown, 12, true], # 14
  [Exc, ~, [12]], # 15
  [Region, {catch: true, eval_id: 1}, [15]], # 16
  [EntryWrite, ~, [13, 15], 16, Unknown, 12, true], # 17
  [Region, {eval_entry: 5, eval_id: 1}, [14, 17]], # 18
  [Phi, {region: 18}, [8, 1], ~, "Maybe[Int]"], # 19
  [Constant, {const_type: string, value: ran}, ~, ~, Str], # 20
  [Constant, {const_type: string, value: "too few"}, ~, ~, Str], # 21
  [TernaryExpr, ~, [19, 20, 21], ~, Str], # 22
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 23
  [Print, ~, [6, 7, 22, 23], 18, "Maybe[Boolean]"], # 24
  [Phi, {memory: true, region: 18}, [14, 17], ~, Unknown], # 25
  [Return, {implicit: true}, [1], 24, ~, 25]]} # 26
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.036"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```
