# Regex

Regex match, compiled-regex (qr//), and substitution idioms.

Core regex is runtime-free (RF): a literal pattern is a compile-time-known
mini-language, and the regex sub-compiler (campaign group G6) lowers it to an
inlined matcher producing `(matched?, $1, $2, ...)` — no libperl, no
perl-regex-engine. `qr//` compiles a matcher value (a `Constant` of
const_type "regex" applied via `Match`); `s///` is match + Str rewrite riding
on G3's Str representation. All cases in this topic are L: GREEN against that
sub-compiler. (The genuinely-out-of-scope regex feature is only
`(?{ perl code })` — embedded runtime code; core patterns are RF. Alternation,
\Q\E, /g and friends are tracked as G6 fast-follows, zhi 019eb073.)

Archive sources: `archive/pu-2026-03-24:t/corpus/ir/regex-match.chalk` (R1
adapted to a runnable form), `archive/pu-2026-03-24:t/corpus/ir/regex-qr.chalk`
(R2 adapted), and a substitution variant (R3).

## R1 regex match (=~)

The `=~` operator applies a literal regex to a string subject. The literal
pattern is a compile-time-known mini-language: the regex sub-compiler lowers it
to an inlined matcher that produces `(matched?, $1, $2, ...)` runtime-free —
no libperl/regex-engine dependency.

Source: `archive/pu-2026-03-24:t/corpus/ir/regex-match.chalk`
(`if ($x =~ m/pattern/) { 1 }` — adapted to a runnable form with concrete values).

```perl
# source
use 5.42.0;
my $s = "foobar";
say($s =~ /foo/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("foobar") :Str
%m      = RegexMatch(%s, pattern: "foo") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [10], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: foobar}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: foo}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [Print, ~, [6, 7], 0, "Maybe[Boolean]"], # 8
  [MemStart], # 9
  [Return, {implicit: true}, [8], 8, ~, 9]]} # 10
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R2 qr// compiled regex

The `qr//` operator compiles a regex into a first-class matcher value. The regex
sub-compiler lowers the literal pattern to that matcher value runtime-free, and a
subsequent `=~` is an application of the same matcher (`Match` over a `Constant`
of const_type "regex" — statically resolved, no libperl dependency).

Source: `archive/pu-2026-03-24:t/corpus/ir/regex-qr.chalk`
(`my $re = qr/\d+/;` — adapted to a runnable form that also exercises the match).

```perl
# source
use 5.42.0;
my $re = qr/foo/;
my $s = "foobar";
say($s =~ $re ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%qr     = Constant("foo", const_type: "regex") :Regex
%s      = Constant("foobar") :Str
%m      = Match(%s, %qr) :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [11], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: foobar}, ~, ~, Str], # 1
  [Constant, {const_type: regex, flags: u, value: foo}, ~, ~, Regex], # 2
  [Match, {flags: u}, [1, 2], ~, Boolean], # 3
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 4
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 5
  [TernaryExpr, ~, [3, 4, 5], ~, Int], # 6
  [Coerce, {from_repr: Int, to_repr: Str}, [6], ~, Str], # 7
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 8
  [Print, ~, [7, 8], 0, "Maybe[Boolean]"], # 9
  [MemStart], # 10
  [Return, {implicit: true}, [9], 9, ~, 10]]} # 11
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R3 regex substitution (s///)

The `s///` operator is a match followed by a Str rewrite. The match rides on the
regex sub-compiler and the rewrite rides on G3's Str representation — both
runtime-free, no libperl/regex-engine dependency.

```perl
# source
use 5.42.0;
my $s = "foobar";
$s =~ s/foo/baz/;
say($s);
```

```behavior
stdout: bazbar\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("foobar") :Str
%result = RegexSubst(%s, pattern: "foo", replacement: "baz") :Str
%nl = Constant("\n") :Str
%p  = Print(%result, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [11], nodes: [
  [Start], # 0
  [MemStart], # 1
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Unknown, 1], # 2
  [Constant, {const_type: string, value: foobar}, ~, ~, Str], # 3
  [Assign, ~, [2, 3], 0, Str, 1, true], # 4
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Unknown, 4], # 5
  [RegexSubst, {flags: u, pattern: foo, replacement: baz}, [5], 4, Str, 4, true], # 6
  [LexicalAccess, {sigil: $, symbol: s}, ~, ~, Str, 6], # 7
  [Coerce, {from_repr: Unknown, to_repr: Str}, [7], ~, Str], # 8
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 9
  [Print, ~, [8, 9], 6, "Maybe[Boolean]"], # 10
  [Return, {implicit: true}, [10], 10, ~, 6]]} # 11
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R4 anchored match (^)

A `^`-anchored pattern matches only at the start of the subject. The regex
sub-compiler (G6 T1) lowers `^` by collapsing the slide loop to offset 0: the
matcher tries the literal once at position 0 and reports no-match if it fails
there, rather than sliding. Runtime-free, libperl-free.

```perl
# source
use 5.42.0;
my $s = "foobar";
say($s =~ /^foo/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("foobar") :Str
%m      = RegexMatch(%s, pattern: "^foo") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [10], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: foobar}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: "^foo"}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [Print, ~, [6, 7], 0, "Maybe[Boolean]"], # 8
  [MemStart], # 9
  [Return, {implicit: true}, [8], 8, ~, 9]]} # 10
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R5 character class match

A character class `[...]` matches one subject byte against a set of ranges and
members; `\d`/`\w`/`\s` are shorthand classes and `.` matches any byte except
newline. The regex sub-compiler (G6 T2) lowers each class atom to a range-icmp
predicate over the loaded byte — runtime-free, libperl-free.

```perl
# source
use 5.42.0;
my $s = "a9z";
say($s =~ /[0-9]/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("a9z") :Str
%m      = RegexMatch(%s, pattern: "[0-9]") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [10], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: a9z}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: "[0-9]"}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [Print, ~, [6, 7], 0, "Maybe[Boolean]"], # 8
  [MemStart], # 9
  [Return, {implicit: true}, [8], 8, ~, 9]]} # 10
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R6 quantified identifier match

Greedy quantifiers (`*`, `+`, `?`, `{n,m}`) make an atom consume a variable
number of bytes. The regex sub-compiler (G6 T3) emits a greedy-consume loop
plus a backoff loop per quantified atom, so a failed continuation backs off
one repetition and retries (correct greedy backtracking via runtime loop
structure). This case is the dominant lib/ pattern shape: anchored class +
quantified class (a Perl identifier check).

```perl
# source
use 5.42.0;
my $s = "foo_1";
say($s =~ /^[A-Za-z_][A-Za-z0-9_]*$/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("foo_1") :Str
%m      = RegexMatch(%s, pattern: "^[A-Za-z_][A-Za-z0-9_]*$") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [10], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: foo_1}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: "^[A-Za-z_][A-Za-z0-9_]*$"}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [Print, ~, [6, 7], 0, "Maybe[Boolean]"], # 8
  [MemStart], # 9
  [Return, {implicit: true}, [8], 8, ~, 9]]} # 10
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R7 negated match (!~)

The `!~` operator is the negation of `=~`. Perl compiles it to a `match` op
wrapped in a `not` op (there is no distinct notmatch op), so the producer emits
`Not(RegexMatch(...))` — the already-lowered `RegexMatch` matcher feeding the
runtime-free `Not` (an i1 xor). No dedicated NotMatch lowering is needed; the
negation rides on the existing Match + Not arms. This case uses a pattern that
DOES match the subject, so the negation must flip a real match to false (the
ternary takes the else arm) — a bilateral check against R1's matching `=~`.

```perl
# source
use 5.42.0;
my $s = "hello";
say($s !~ /ell/ ? 111 : 222);
```

```behavior
stdout: 222\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%s      = Constant("hello") :Str
%m      = RegexMatch(%s, pattern: "ell") :Boolean
%nm     = Not(%m) :Boolean
%t      = Constant(111) :Int
%e      = Constant(222) :Int
%result = TernaryExpr(%nm, %t, %e) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [11], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: hello}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: ell}, [1], ~, Boolean], # 2
  [Not, ~, [2], ~, Boolean], # 3
  [Constant, {const_type: integer, value: "111"}, ~, ~, Int], # 4
  [Constant, {const_type: integer, value: "222"}, ~, ~, Int], # 5
  [TernaryExpr, ~, [3, 4, 5], ~, Int], # 6
  [Coerce, {from_repr: Int, to_repr: Str}, [6], ~, Str], # 7
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 8
  [Print, ~, [7, 8], 0, "Maybe[Boolean]"], # 9
  [MemStart], # 10
  [Return, {implicit: true}, [9], 9, ~, 10]]} # 11
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R8 unbound match reads $_ (t/base/pat.t blocker)

A match with no `=~` binding takes its subject from `$_`. In the optree that
subject is not an operand at all: the op carries no pad target and pushes
nothing (measured, perl 5.42: `targ=0 flags=0x02`), where a lexical subject is
the pad target (`targ=1 flags=0x02`) and a package subject is pushed with
OPf_STACKED (`targ=0 flags=0x46`).

The producer read `$op->targ` unconditionally, so both targ-less forms got a
fabricated read of pad slot 0 — emitted as `LexicalAccess(varname: "$?0")`, which
names no variable. That reached the backend unstamped and GAPped there, and the
GAP text blamed TypeInference ("fix TypeInference so this node carries an
explicit repr"). Stamping it would have compiled a match against an
uninitialized slot: a silent wrong answer in place of a loud refusal.

`$_` is the package scalar `main::_`, so an unbound match now builds the SAME
`StashAccess` node an explicit `$_ = ...` store builds. The two hash-cons to one
node, which is what makes the read observe the store (measured: one
`StashAccess` with both the `Assign` and the `RegexMatch` as consumers) and what
gives the read its Str repr, exactly as A19 describes for `our $g`.

Under package-scalar SSA the variable itself does not appear in the graph: an
assignment is a DEFINITION, so later reads resolve to the bound value and a
constant-valued binding folds. The BEHAVIOR leg is what pins this case — the
returned value is only correct if the binding was updated at each definition.

```perl
# source
use 5.42.0;
$_ = "test";
say(/^test/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%c      = Constant("test") :Str
%m      = RegexMatch(%c, pattern: "^test") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [12], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: test}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: "^test"}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [EntryDef, {package: main, sigil: $, symbol: _}, ~, ~, Scalar], # 8
  [MemStart], # 9
  [EntryWrite, ~, [8, 1], 0, Unknown, 9, true], # 10
  [Print, ~, [6, 7], 10, "Maybe[Boolean]"], # 11
  [Return, {implicit: true}, [11], 11, ~, 10]]} # 12
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R8b unbound match against a NON-matching $_ (bilateral)

R8's partner: the identical program with only the STORED value changed, so the
same pattern must now fail. This is the case that discriminates a real read of
`$_` from the fabricated slot-0 read — an uninitialized slot does not match
`^test` either, so R8's polarity alone would pass against the bug. Only a pair
that changes the stored value and sees the answer change proves the match is
reading what the store wrote.

Under package-scalar SSA the variable itself does not appear in the graph: an
assignment is a DEFINITION, so later reads resolve to the bound value and a
constant-valued binding folds. The BEHAVIOR leg is what pins this case — the
returned value is only correct if the binding was updated at each definition.

```perl
# source
use 5.42.0;
$_ = "nope";
say(/^test/ ? 1 : 0);
```

```behavior
stdout: 0\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%c      = Constant("nope") :Str
%m      = RegexMatch(%c, pattern: "^test") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [12], nodes: [
  [Start], # 0
  [Constant, {const_type: string, value: nope}, ~, ~, Str], # 1
  [RegexMatch, {flags: u, pattern: "^test"}, [1], ~, Boolean], # 2
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 3
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 4
  [TernaryExpr, ~, [2, 3, 4], ~, Int], # 5
  [Coerce, {from_repr: Int, to_repr: Str}, [5], ~, Str], # 6
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 7
  [EntryDef, {package: main, sigil: $, symbol: _}, ~, ~, Scalar], # 8
  [MemStart], # 9
  [EntryWrite, ~, [8, 1], 0, Unknown, 9, true], # 10
  [Print, ~, [6, 7], 10, "Maybe[Boolean]"], # 11
  [Return, {implicit: true}, [11], 11, ~, 10]]} # 12
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```

## R9 match bound to a PACKAGE scalar (OPf_STACKED subject)

The third subject form: `$g =~ /re/` where `$g` is a package scalar. The subject
is pushed onto the stack by a preceding `gvsv` and the match op carries
OPf_STACKED (`0x40`) with no pad target — so it hit the same fabricated slot-0
read as R8 and GAPped identically. The subject is popped from the stack now.

A RUNTIME pattern applied to a pushed subject (`$g =~ $re`) puts TWO values on
the stack and is a declared GAP: the pop order would have to be established
before either could be taken safely, and guessing it is how a subject and a
matcher get swapped silently.

Under package-scalar SSA the variable itself does not appear in the graph: an
assignment is a DEFINITION, so later reads resolve to the bound value and a
constant-valued binding folds. The BEHAVIOR leg is what pins this case — the
returned value is only correct if the binding was updated at each definition.

```perl
# source
use 5.42.0;
our $g = "test";
say($g =~ /^test/ ? 1 : 0);
```

```behavior
stdout: 1\n
return: Bool:1
context: scalar
```

```ir
%start = Start()
%c      = Constant("test") :Str
%m      = RegexMatch(%c, pattern: "^test") :Boolean
%one    = Constant(1) :Int
%zero   = Constant(0) :Int
%result = TernaryExpr(%m, %one, %zero) :Int
%nl = Constant("\n") :Str
%co_p  = Coerce(%result : Int -> Str) :Str
%p  = Print(%co_p, %nl)
return %p
control: %start -> %p
L: GREEN
```

```son
main::__PROGRAM__: {start: 0, returns: [3], nodes: [
  [Start], # 0
  [Constant, {const_type: undef, value: ~}, ~, ~, Undef], # 1
  [MemStart], # 2
  [Return, {implicit: true}, [1], 0, ~, 2]]} # 3
main::corpus_case: {start: 0, returns: [13], nodes: [
  [Start], # 0
  [EntryDef, {package: main, sigil: $, symbol: g}, ~, ~, Scalar], # 1
  [Constant, {const_type: string, value: test}, ~, ~, Str], # 2
  [MemStart], # 3
  [EntryWrite, ~, [1, 2], 0, Unknown, 3, true], # 4
  [EntryDef, {package: main, sigil: $, symbol: g}, ~, ~, Str, 4], # 5
  [RegexMatch, {flags: u, pattern: "^test"}, [5], ~, Boolean], # 6
  [Constant, {const_type: integer, value: "1"}, ~, ~, Int], # 7
  [Constant, {const_type: integer, value: "0"}, ~, ~, Int], # 8
  [TernaryExpr, ~, [6, 7, 8], ~, Int], # 9
  [Coerce, {from_repr: Int, to_repr: Str}, [9], ~, Str], # 10
  [Constant, {const_type: string, value: "\n"}, ~, ~, Str], # 11
  [Print, ~, [10, 11], 4, "Maybe[Boolean]"], # 12
  [Return, {implicit: true}, [12], 12, ~, 4]]} # 13
"BEGIN 1": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
"BEGIN 2": {start: 0, returns: [4], nodes: [
  [Start], # 0
  [Constant, {const_type: number, value: "5.042"}, ~, ~, Num], # 1
  [MemStart], # 2
  [Call, {dispatch_kind: builtin, name: require, param_names: []}, [1], 0, Unknown, 2, true], # 3
  [Return, {implicit: true}, [3], 3, ~, 3]]} # 4
```
