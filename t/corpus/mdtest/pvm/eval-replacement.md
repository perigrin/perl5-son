# The replacement that is a program

`s///e`, `s///ee` and `eval STRING` -- the three places where a region of
source is handed back to the compiler rather than read as text.

**Tier 14 recursive.** Introduces `entereval`, `substcont`. Depends on
09_regex.

`substcont` is what `/e` actually adds. Plain `s/a/z/` is one `subst` op
taking a constant; `s/a/$n+1/e` is `subst(replstart->)` with the
replacement's own ops -- `padsv`, `const`, `add` -- executed between it and
a `substcont` that loops back for the next match. `substcont` is the
re-entry made visible: the op that returns control to the substitution
after the embedded program has run.

`entereval` is what the SECOND `e` adds, and what a bare `eval STRING`
is. It is the only op in this corpus that compiles Perl the compiler
never saw.

Every replacement here is deliberately unfoldable. Measured,
`s/a/uc("z")/e` compiles to `const[PV "Z"] s/FOLD` and a plain `subst` --
the optimiser erases the `/e` completely, and the case would measure the
same thing as tier 09's plain substitution.

## The `/e` flag: an expression in the replacement half

`/e` makes the replacement a Perl EXPRESSION rather than a string: the
lexer must hand the region between the second and third delimiter back to
the parser.

The token claims record where the re-entry has NOT yet happened. At the
lexical layer `s/a/$n+1/e` is ONE quote-like operator, the same as tier
09's `s/a/z/`: the `+` between its delimiters is inside its text, not a
token beside it. A lexer that emitted that `+` as an operator would have
lexed the replacement instead of delimiting it, which is the error this
tier exists to catch -- the region is handed to the PARSER, which lexes it
in a second pass.

`$n` is declared on its own line and so does appear as a variable token
there; only the `+` is unique to the replacement, which is why it is the
one the `no` claim names.

```perl
my $s = "abc";
my $n = 1;
$s =~ s/a/$n+1/e;
print "$s\n";
```

```behavior
parses: yes
```

```output
2bc
```

```tokens
one quote-like operator whose text is "s/a/$n+1/e"
no operator whose text is "+"
```

```ir
main::__PROGRAM__: {start: 0, returns: [15], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Unknown, 2, ~, true], # 3
  [Constant, {const_type: string, value: abc}, ~, ~, Str], # 4
  [Assign, ~, [3, 4], 0, Str, 2, true], # 5
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Str, 5, ~, true], # 6
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 7
  [Add, ~, [7, 7], ~, Int], # 8
  [RegexSubst, {flags: "", pattern: a, replacement: ""}, [6, 8], 5, Str, 5, true, true], # 9
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Str, 9, ~, true], # 10
  [Coerce, {from_repr: Unknown, to_repr: Str}, [10], ~, Str], # 11
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 12
  [Concat, ~, [11, 12], ~, Str], # 13
  [Print, ~, [13], 9, "Maybe[Boolean]"], # 14
  [Return, {implicit: true}, [1], 14, ~, 9], # 15
  [RegexMatch, {flags: "", pattern: a}, [6], ~, Boolean]]} # 16
```

## A second `e`: the replacement re-read as Perl

A second `e` evaluates the FIRST evaluation's result as Perl: the string
`3*4` is compiled at runtime by code the compiler never saw.

This is the deepest re-entry the corpus contains. `s/b/$c/ee` compiles to
the same `subst(replstart->)` / `substcont` frame as `/e`, with
`entereval` between them: the first `e` evaluates `$c` to the string
`3*4`, the second compiles and runs that string.

The distinction matters lexically because NEITHER `e` is visible to the
lexer as code. The replacement region holds `$c`; the Perl that eventually
runs is `3*4`, which appears in the source only as the contents of a `q{}`
three lines earlier. A lexer cannot reach it at all, and neither can the
optree -- `entereval` is where the source ends.

```perl
my $s = "abc";
my $c = q{3*4};
$s =~ s/b/$c/ee;
print "$s\n";
```

```behavior
parses: yes
```

```output
a12c
```

```tokens
one quote-like operator whose text is "s/b/$c/ee"
one quote-like operator whose text is "q{3*4}"
no operator whose text is "*"
```

```ir
main::__PROGRAM__: {start: 0, returns: [32], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Unknown, 2, ~, true], # 3
  [Constant, {const_type: string, value: abc}, ~, ~, Str], # 4
  [Assign, ~, [3, 4], 0, Str, 2, true], # 5
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Str, 5, ~, true], # 6
  [EntryDef, {metaclass: Scalar, package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 5, ~, true], # 7
  [Constant, {const_type: string, value: ""}, ~, ~, Str], # 8
  [RegexMatch, {flags: "", pattern: b}, [6], ~, Boolean], # 9
  [If, ~, [5, 9], 5], # 10
  [Proj, {index: 0}, [10]], # 11
  [EntryWrite, ~, [7, 8], 11, Unknown, 5, true, true], # 12
  [Call, {dispatch_kind: direct, eval_id: 1, file: "/tmp/qQfPm3wZJI/case.pl", line: 3, name: main::__PROGRAM__::__EVAL__:3:1, package: main, param_names: [], string_eval: true, want: scalar}, ~, 12, Int, 12, true], # 13
  [EntryDef, {metaclass: Scalar, package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 13, ~, true], # 14
  [EntryWrite, ~, [14, 8], 13, Unknown, 13, true, true], # 15
  [Exc, ~, [13]], # 16
  [Region, {catch: true, eval_id: 1}, [16]], # 17
  [EntryWrite, ~, [14, 16], 17, Unknown, 13, true, true], # 18
  [Region, {eval_entry: 11, eval_id: 1}, [15, 18]], # 19
  [Phi, {region: 19}, [13, 1], ~, "Maybe[Int]"], # 20
  [Proj, {index: 1}, [10]], # 21
  [Region, {head: 10}, [19, 21]], # 22
  [Phi, {region: 22}, [20, 1], ~, "Maybe[Int]"], # 23
  [Phi, {memory: true, region: 19}, [15, 18], ~, Unknown], # 24
  [Phi, {memory: true, region: 22}, [24, 5], ~, Unknown], # 25
  [RegexSubst, {flags: "", pattern: b, replacement: ""}, [6, 23], 22, Str, 25, true, true], # 26
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Str, 26, ~, true], # 27
  [Coerce, {from_repr: Unknown, to_repr: Str}, [27], ~, Str], # 28
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 29
  [Concat, ~, [28, 29], ~, Str], # 30
  [Print, ~, [30], 26, "Maybe[Boolean]"], # 31
  [Return, {implicit: true}, [1], 31, ~, 26]]} # 32
main::__PROGRAM__::__EVAL__:3:1: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: integer, value: "12"}, ~, ~, Int], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
```

## `eval STRING`: the re-entry with no delimiter

Every other case in this tier hands back a region the lexer at least had
to FIND: `s///e` has three delimiters, `(?{ })` has a brace pair inside a
pattern, `qr//` freezes one. This has none. The operand is an ordinary
string expression, and what it holds is not known until the expression has
been evaluated.

WHY HERE AND NOT WITH THE BLOCK FORM, since `eval` is one keyword: the two
forms share no op. Measured under 5.42.0, `eval { 1 }` compiles to
`entertry` / `leavetry` -- a control transfer that marks a frame to unwind
to and compiles nothing new, claimed in `06_control`. `eval "1"` compiles
to `entereval`, which compiles Perl the compiler never saw.

Measured, with X unset so the interpolated operand is a runtime value:

    $ perl -MO=Concise,-exec -e 'my $n = $ENV{X} // 2;
      my $r = eval "$n + 1"; print "$r\n";'
    8  <0> padsv[$n:1,3] s
    9  <+> multiconcat(" + 1",-1,4)[t5] sK/STRINGIFY
    a  <1> entereval[t256] sK/1

THERE IS NO `add` IN THAT STREAM, and that absence is the whole case. The
program adds two numbers and emits no addition op, because the `+` is a
character in a string at compile time and becomes an operator only inside
the second compilation `entereval` triggers. `multiconcat` BUILDS the
program text; `entereval` compiles and runs it. One `e` puts the region's
`add` in the outer stream; two `e`s and a bare `eval` do not.

The string is interpolated rather than constant on purpose. `eval "1 + 1"`
still emits `entereval`, but a parser could constant-fold the operand and
the case would no longer measure that the operand is a VALUE.

The output pins `3`, not `2 + 1`. A parser that treated the string as an
ordinary string expression -- never re-entering -- would assign the text
and print it verbatim: a one-token difference in the tree and a five-byte
difference in the output.

```perl
my $n = $ENV{X} // 2;
my $r = eval "$n + 1";
print "$r\n";
```

```behavior
parses: yes
```

```output
3
```

```tokens
one string literal whose text is "\"$n + 1\""
no operator whose text is "+"
```

```ir
main::__PROGRAM__: {start: 0, returns: [29], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [LexicalAccess, {file: 1, shared: 1, sigil: $, symbol: "n"}, ~, ~, Unknown, 2, ~, true], # 3
  [EnvRead, {key: X}, ~, ~, Str, 2, ~, true], # 4
  [Constant, {const_type: integer, value: "2"}, ~, ~, Int], # 5
  [DefinedOr, ~, [4, 5], ~, Str], # 6
  [Assign, ~, [3, 6], 0, Str, 2, true], # 7
  [EntryDef, {metaclass: Scalar, package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 7, ~, true], # 8
  [Constant, {const_type: string, value: ""}, ~, ~, Str], # 9
  [LexicalAccess, {file: 1, shared: 1, sigil: $, symbol: "n"}, ~, ~, Str, 7, ~, true], # 10
  [Coerce, {from_repr: Unknown, to_repr: Str}, [10], ~, Str], # 11
  [Constant, {const_type: string, value: " + 1"}, ~, ~, Str], # 12
  [Concat, ~, [11, 12], ~, Str], # 13
  [Coerce, {from_repr: Str, to_repr: Code}, [13], 7, Code], # 14
  [EntryWrite, ~, [8, 9], 14, Unknown, 7, true, true], # 15
  [Exc, ~, [14]], # 16
  [Region, {catch: true, eval_id: 1}, [16]], # 17
  [EntryWrite, ~, [8, 16], 17, Unknown, 7, true, true], # 18
  [Region, ~, [15, 18]], # 19
  [Phi, {memory: true, region: 19}, [15, 18], ~, Unknown], # 20
  [LexicalAccess, {file: 1, shared: 1, sigil: $, symbol: r}, ~, ~, Unknown, 20, ~, true], # 21
  [Phi, {region: 19}, [14, 1], ~, Unknown], # 22
  [Assign, ~, [21, 22], 19, Unknown, 20, true], # 23
  [LexicalAccess, {file: 1, shared: 1, sigil: $, symbol: r}, ~, ~, Str, 23, ~, true], # 24
  [Coerce, {from_repr: Unknown, to_repr: Str}, [24], ~, Str], # 25
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 26
  [Concat, ~, [25, 26], ~, Str], # 27
  [Print, ~, [27], 23, "Maybe[Boolean]"], # 28
  [Return, {implicit: true}, [1], 28, ~, 23]]} # 29
```

## `eval STRING` writes the lexical it shares a frame with

The evaluated string runs in the enclosing frame, so it can assign any
lexical in scope -- here `$i` -- and the read after it must see the write.
Nothing in the optree before the eval says the write happens: the store
exists only in source the compiler sees at run time. B::SoN compiles a
constant string over the lexicals it names, and keeps every lexical in
memory where the string is made at run time; forwarding `$i`'s value from
before the eval printed `i=0`.

```perl
my $i = 0;
eval q{$i = 1};
print "i=$i\n";
```

```behavior
parses: yes
```

```output
i=1
```

```ir
main::__PROGRAM__: {start: 0, returns: [25], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [Constant, {const_type: string, value: "i="}, ~, ~, Str], # 2
  [MemStart], # 3
  [LexicalAccess, {sigil: $, symbol: i}, ~, ~, Unknown, 3, ~, true], # 4
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 5
  [Assign, ~, [4, 5], 0, Int, 3, true], # 6
  [MakeCell, {captured_written: true, cell_name: $i}, [1], 6, Ref, 6, true, true], # 7
  [EntryDef, {metaclass: Scalar, package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 7, ~, true], # 8
  [Constant, {const_type: string, value: ""}, ~, ~, Str], # 9
  [EntryWrite, ~, [8, 9], 7, Unknown, 7, true, true], # 10
  [Call, {dispatch_kind: direct, eval_id: 1, file: "/tmp/qQfPm3wZJI/case.pl", line: 2, name: main::__PROGRAM__::__EVAL__:2:1, package: main, param_names: [], string_eval: true, want: void}, ~, 10, Int, 10, true], # 11
  [EntryDef, {metaclass: Scalar, package: main, sigil: $, symbol: "@"}, ~, ~, Scalar, 11, ~, true], # 12
  [EntryWrite, ~, [12, 9], 11, Unknown, 11, true, true], # 13
  [Exc, ~, [11]], # 14
  [Region, {catch: true, eval_id: 1}, [14]], # 15
  [EntryWrite, ~, [12, 14], 15, Unknown, 11, true, true], # 16
  [Region, {eval_entry: 7, eval_id: 1}, [13, 16]], # 17
  [Phi, {memory: true, region: 17}, [13, 16], ~, Unknown], # 18
  [CellRead, ~, [7], ~, Unknown, 18, ~, true], # 19
  [Coerce, {from_repr: Unknown, to_repr: Str}, [19], ~, Str], # 20
  [Concat, ~, [2, 20], ~, Str], # 21
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 22
  [Concat, ~, [21, 22], ~, Str], # 23
  [Print, ~, [23], 17, "Maybe[Boolean]"], # 24
  [Return, {implicit: true}, [1], 24, ~, 18], # 25
  [AnonSub, {captures: [$i], name: main::__PROGRAM__::__EVAL__:2:1}, [7], ~, CodeRef]]} # 26
main::__PROGRAM__::__EVAL__:2:1: {start: 0, returns: [5], nodes: [
  [Start], # 0
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 1
  [CellParam, {index: 0, name: $i}, ~, ~, Ref], # 2
  [MemStart], # 3
  [CellWrite, ~, [2, 1], 0, Scalar, 3, true, true], # 4
  [Return, {implicit: true}, [1], 4, ~, 4]]} # 5
```
