# Gaps chalk's own lib/ found

Programs reduced from modules in chalk's lib/ that B::SoN refused or
emitted wrongly once they began to translate. Added here by B::SoN and sent
to pvm to place in its tiers; this file is replaced when the corpus is next
copied from pvm.

**Tier 07 subroutines.** Introduces nothing. Depends on 06_control.

## An early return, an or-die, and a guarded return

Three ways out of one sub, and one way through. The value returned on the way through is computed after the `or die`; it must not be read before the variables it uses exist.

```perl
my %cache = (hb => "cached");
sub make {
    my ($op) = @_;
    if ($op eq "P") { return "phi" }
    my $key = $op or die "no op\n";
    return $cache{"h$key"} if exists $cache{"h$key"};
    return "new $key";
}
print make("P"), " ", make("a"), " ", make("b"), "\n";
```

```behavior
parses: yes
```

```output
phi new a cached
```

## A main:: sub and another package's sub, named from a class

Inside a class block a bare name is the class's own sub. `main::helper()` and `\&Other::helper` keep their packages.

```perl
use v5.42.0;
use experimental 'class';
sub helper { "main helper" }
package Other { sub helper { "other helper" } }
class Widget {
    method call_main  { main::helper() }
    method ref_other  { my $r = \&Other::helper; $r->() }
}
my $w = Widget->new;
print $w->call_main, "; ", $w->ref_other, "\n";
```

```behavior
parses: yes
```

```output
main helper; other helper
```

## Guards that call, then an if, in a loop body

Each `next unless` guard calls methods; the statements after the last guard run once per element that passes all three.

```perl
package Node { sub new { my ($c, %a) = @_; bless {%a}, $c } sub kind { $_[0]{kind} } sub owner { $_[0]{owner} } sub name { $_[0]{name} } }
sub matching {
    my ($loop, $nodes) = @_;
    my @found;
    for my $n (@$nodes) {
        next unless defined $n && $n->can('kind');
        next unless $n->kind eq 'Phi';
        my $owner = $n->owner;
        next unless defined $owner && $owner->name eq $loop->name;
        my $label = $n->name;
        if (defined $label) {
            push @found, $label;
        }
    }
    return join(",", @found);
}
my $loop = Node->new(name => 'L');
my @nodes = (Node->new(kind => 'Phi', owner => $loop, name => 'a'), undef,
             Node->new(kind => 'X'), Node->new(kind => 'Phi', owner => Node->new(name => 'M'), name => 'b'),
             Node->new(kind => 'Phi', owner => $loop));
print matching($loop, \@nodes), "\n";
```

```behavior
parses: yes
```

```output
a
```

## A guarded return inside an if, then a loop

One arm of the inner `if` leaves the sub; the other falls through to the loop after the outer `if`, which runs once.

```perl
sub walk {
    my ($op, $items) = @_;
    my @chain;
    if ($op eq "If" || $op eq "S") {
        push @chain, $op;
        return "stopped at @chain" if $op eq "If";
    }
    for my $item (@$items) { push @chain, $item }
    return "@chain";
}
print walk("If", [1]), " | ", walk("S", [2, 3]), " | ", walk("X", [4]), "\n";
```

```behavior
parses: yes
```

```output
stopped at If | S 2 3 | 4
```

## A ternary passed to a sub, its arm reading a lexical

Perl passes arguments by alias and marks each one modifiable, the ternary's arms included; the arm still reads `$values`.

```perl
sub count_of { my ($label, $list) = @_; return "$label=" . scalar(@$list) }
sub build {
    my %args = @_;
    my $values = delete $args{values};
    return count_of("inputs", (defined $values ? $values : []));
}
print build(values => [1, 2, 3]), " ", build(), "\n";
```

```behavior
parses: yes
```

```output
inputs=3 inputs=0
```

## A guarded return as the last statement

`return X if C` is `C and return X`. As the last statement it takes the caller's context, so when C fails the sub returns C: false for `if`, the value itself for `unless`.

```perl
sub big   { my ($k) = @_; return "big" if $k > 1 }
sub truthy { my ($k) = @_; return "none" unless $k }
print "[", scalar(big(0)), "] [", big(5), "] [", truthy("value"), "] [", truthy(0), "]\n";
```

```behavior
parses: yes
```

```output
[] [big] [value] [none]
```

## A guarded store into shared state after a next

After the `next unless` guard, each increment runs only when its own guard holds -- a file-scope lexical and a package scalar alike.

```perl
my $seen = 0;
our $total = 0;
sub tally {
    for my $x (@_) {
        next unless $x > 1;
        $seen++ if $x > 2;
        if ($x > 2) { $total += $x }
    }
    return "$seen $total";
}
print tally(1, 3, 0, 5, 2), "\n";
```

```behavior
parses: yes
```

```output
2 8
```

## A defined-ternary default and a defined-or default agree

For a plain lexical, `defined $v ? $v : []` and `$v // []` give the same value for every input -- undef, false values, a string, a reference -- and the default is a fresh array each time.

```perl
sub by_ternary { my ($v) = @_; my $r = defined $v ? $v : []; return ref $r ? "ref(" . scalar(@$r) . ")" : $r }
sub by_dor     { my ($v) = @_; my $r = $v // [];              return ref $r ? "ref(" . scalar(@$r) . ")" : $r }
for my $in (undef, 0, "", "x", [1, 2]) {
    print by_ternary($in) eq by_dor($in) ? "same " : "differ ", by_dor($in), "\n";
}
```

```behavior
parses: yes
```

```output
same ref(0)
same 0
same 
same x
same ref(2)
```

## A defined-ternary evaluates its operand twice; defined-or once

The two spellings differ when the operand has an effect: the ternary runs it for the test and again for the value, so it sees the second result; `//` runs it once.

```perl
my $fetches = 0;
sub next_value { $fetches++; return $fetches > 1 ? "second" : "first" }
$fetches = 0; my $t = defined(next_value()) ? next_value() : "none"; print "ternary: $t after $fetches\n";
$fetches = 0; my $d = next_value() // "none";                      print "dor: $d after $fetches\n";
```

```behavior
parses: yes
```

```output
ternary: second after 2
dor: first after 1
```

## An empty return is the empty list

A bare `return` and `return ()` give a list caller nothing and a scalar caller undef; beside a `return LIST` each caller still gets its own reading.

```perl
sub collect { my ($n) = @_; return () unless defined $n; my @c = map { "n$_" } 1 .. $n; return @c }
sub pair    { my ($n) = @_; return unless $n; return ($n, $n + 1) }
my @a = collect(2); my @b = collect(undef); my @p = pair(0); my $s = pair(3);
print scalar(@a), " ", scalar(@b), " ", scalar(@p), " $s\n";
```

```behavior
parses: yes
```

```output
2 0 0 4
```

## An array built from a parameter after a guard

The array is built after the early return, from the parameter the first statement binds.

```perl
sub range_of { my ($n) = @_; return 0 unless $n; my @c = (1 .. $n); return scalar(@c) }
print range_of(0), " ", range_of(4), "\n";
```

```behavior
parses: yes
```

```output
0 4
```

## A list call or the empty list, chosen by a ternary

The empty arm `()` contributes no elements; the array holds the call's two or nothing.

```perl
sub two { return (1, 2) }
sub pick { my ($p) = @_; my @c = defined $p ? two() : (); return scalar(@c) }
print pick(1), " ", pick(undef), "\n";
```

```behavior
parses: yes
```

```output
2 0
```

## A copy changed through a reference

`%then` is a copy of `%pre`; changing it through `\%then` leaves `%pre` alone.

```perl
sub add_key { my ($h) = @_; $h->{added} = 1 }
sub branch { my ($src) = @_; my %pre = %$src; my %then = %pre; add_key(\%then);
             return join(",", sort keys %pre) . " | " . join(",", sort keys %then) }
print branch({ base => 1 }), "\n";
```

```behavior
parses: yes
```

```output
base | added,base
```

## A lexical declared bare, set in a branch, passed to a sub

`my $found;` declares the variable before the `if`; the store inside the arm is not its declaration.

```perl
sub load { "loaded " . ($_[0] // "nothing") }
sub find { my ($want) = @_; my $found; if ($want) { $found = "it"; } return load($found) }
print find(1), "; ", find(0), "\n";
```

```behavior
parses: yes
```

```output
loaded it; loaded nothing
```

## A store, then last, read after the loop

The store on the arm that leaves the loop is the value after it; when the loop runs out, the variable is still undef.

```perl
sub load { "loaded " . ($_[0] // "nothing") }
sub search { my $found; for my $c (@_) { if ($c eq "b") { $found = $c; last; } } return load($found) }
print search("a", "b", "c"), "; ", search("a"), "\n";
```

```behavior
parses: yes
```

```output
loaded b; loaded nothing
```

## A list repeated, and a string repeated

`(LIST) x N` makes N copies of the list's elements; `STR x N` makes one string.

```perl
my $n = 3;
my @dashes = ("-") x $n;
my @pairs  = (1, 2) x 2;
print scalar(@dashes), " [@pairs] ", "=" x $n, "\n";
```

```behavior
parses: yes
```

```output
3 [1 2 1 2] ===
```

## A postfix if and a postfix unless that rebind a lexical

Each modifier rebinds a lexical on one path; the value after it is the old one when the guard fails. pvm's corpus had no statement-modifier assignment.

```perl
sub describe {
    my ($value, $quantifier) = @_;
    my $str = ref $value ? "<ref>" : $value;
    $str .= $quantifier if defined $quantifier;
    my $sign = "+";
    $sign = "-" unless $value gt "m";
    return "$sign$str";
}
print describe("a", "*"), " ", describe("z"), " ", describe([1], "?"), "\n";
```

```behavior
parses: yes
```

```output
-a* +z -<ref>?
```


## An element store in a returned ternary

A ternary whose arm stores an element yields the stored value. Returned, it is in the caller's context, so the value must not be dropped as if it were void.

```perl
sub f { my @a = (0); return $_[0] ? ($a[0] = 7) : 8 }
print f(1), f(0), "\n";
```

```behavior
parses: yes
```

```output
78
```

## A hash element chosen by a ternary inside a call's argument list

The element in the arm is a deferred lvalue (the callee could write it). It is not a store, so the ternary is an ordinary value select.

```perl
sub g { return join ",", @_ }
sub f { my %o = @_; return g(r => (exists $o{a} ? $o{a} : 'dflt')) }
print f(a => 1), " ", f(b => 2), "\n";
```

```behavior
parses: yes
```

```output
r,1 r,dflt
```

## A sprintf of an element, then a call that writes it

A sprintf argument is flagged as a deferred lvalue, but sprintf only reads it. Its value must be the element before the callee writes through `$_[0]`.

```perl
sub g { $_[0] = 5 }
my %h = (a => 1);
my $c = 1;
my $x = sprintf("%s", $c ? $h{a} : 8);
g($h{a});
print "$x $h{a}\n";
```

```behavior
parses: yes
```

```output
1 5
```

## sprintf arguments read before a store

A `%s`-only sprintf becomes a multiconcat. Both forms read their element arguments where they stand.

```perl
my %h = (a => 1);
my @a = (2);
my $x = sprintf("%s %d", $h{a}, $a[0]);
$h{a} = 5;
$a[0] = 6;
print "$x $h{a} $a[0]\n";
```

```behavior
parses: yes
```

```output
1 2 5 6
```

## A block comparator that calls a method

A comparator block that calls a sub or declares a `my` gets a real scope, which perl's optimizer leaves as an ex-leave; it is still a block, not a comparator chosen at runtime.

```perl
package N { sub new { bless { n => $_[1] }, $_[0] } sub name { $_[0]{n} } }
my @ns = map { N->new($_) } qw(pear apple fig);
my @by = sort { $a->name cmp $b->name } @ns;
print join(" ", map { $_->name } @by), "\n";
my @len = sort { my $x = length $a->name; $x <=> length $b->name } @ns;
print join(" ", map { $_->name } @len), "\n";
```

```behavior
parses: yes
```

```output
apple fig pear
fig pear apple
```

## An in-place sort in one arm

Perl folds `@a = sort ... @a` into the sort. Inside an `if` arm, the join must merge the array, not its count.

```perl
my @a = (3,1,2);
if (!@ARGV) { @a = sort { my $t=$a; $t <=> $b } @a }
print "@a\n";
```

```behavior
parses: yes
```

```output
1 2 3
```

## A comparator sort on the right of an untaken &&

The sort is pinned in the &&'s arm. The binding of the && value must sit after the join, not inside the arm.

```perl
sub c { $a <=> $b }
my @r = @ARGV && sort c 3,1,2;
print scalar(@r), "\n";
```

```behavior
parses: yes
```

```output
1
```

## Two targets from a ternary of a list call

The value merges two arms of unknown arity. Perl spreads it over the targets at runtime.

```perl
sub f {(1,2)}
my ($x,$y) = !@ARGV ? f() : ();
print "$x $y\n";
```

```behavior
parses: yes
```

```output
1 2
```

## A returned eval that may die, called both ways

A list caller gets () when the body dies, and a scalar caller gets undef.

```perl
sub w { return eval { die "x\n" if $_[0]; 5 } }
my @r = w(1); my $s = w(1);
print scalar(@r), " ", defined $s ? "d" : "u", " ", w(0), "\n";
```

```behavior
parses: yes
```

```output
0 u 5
```

## A comparator block that calls a method

Every comparator in chalk's lib/ that refused calls a method on `$a` and `$b`. A block that calls a sub gets a real leave, which perl nulls, so the comparator slot holds an ex-leave rather than a scope. It is still an inline block, and it sorts by what it returns.

```perl
package Node { sub new { bless { id => $_[1] }, $_[0] } sub id { $_[0]{id} } }
my %member = map { $_ => Node->new($_) } qw(n3 n1 n2);
print join(",", map { $_->id } sort { $a->id cmp $b->id } values %member), "\n";
```

## A sort inside a list-context eval

An eval's value in list context is a list. The sort runs in list context and the eval yields all of it. A die in the comparator is caught, leaves the list empty, and sets `$@`.

```perl
my @r = eval { sort { die "boom\n" if $a == 2; $a <=> $b } 3, 1, 2 };
print "[@r] $@";
```

```behavior
parses: yes
```

```output
[] boom
```

## A defined-or that returns inside an if arm

Reduced from TypeLibrary::operand_repr_for_ir_op. The fallback leaves the sub; on the path that goes on, the value is the left side.

```perl
sub repr {
    my ($sig, $want) = @_;
    my $w;
    if ($want) {
        my $args = $sig->{args} // return "none";
        $w = $args + 1;
    } else {
        $w = 0;
    }
    return $w;
}
print repr({args => 2}, 1), " ", repr({}, 1), " ", repr({}, 0), "\n";
```

```behavior
parses: yes
```

```output
3 none 0
```

## A last guarded by a seen-hash increment in a foreach

Reduced from TypedInvariant::_arm_proj_of. The increment runs only when the left side lets it, and the and/or is a guard, not the loop condition.

```perl
sub count {
    my %seen;
    my $c = 0;
    for my $x (@_) {
        last if $x > 1 && $seen{$x}++;
        $c++;
    }
    return $c;
}
print count(1, 2, 3, 2, 5), "\n";
```

```behavior
parses: yes
```

```output
3
```

## A defined-or that nexts, after a next unless

Reduced from TypeInference::_count_unknown. The rest of the body after the first guard holds a second one, whose fallback goes to the next iteration.

```perl
sub unknowns {
    my $n = 0;
    for my $x (@_) {
        next unless defined $x && length $x;
        my $r = $x // next;
        $n++ if $r eq "U";
    }
    return $n;
}
print unknowns("U", undef, "V", "", "U"), "\n";
```

```behavior
parses: yes
```

```output
2
```

## An or-last whose value is kept

In value context the guard yields its left side on the path that goes on.

```perl
sub upto_false {
    my $s = "";
    for my $x (@_) {
        my $r = $x || last;
        $s .= $r;
    }
    return $s;
}
print upto_false("a", "b", 0, "c"), "\n";
```

```behavior
parses: yes
```

```output
ab
```

## An if that moves the counter and nexts in a C-style for

Reduced from EmitHelpers::_emit_hash_ref_expr. The step is the loop's continue block, and the if is the first statement of the body, not its condition.

```perl
sub pairs {
    my @p = @_;
    my @o;
    for (my $i = 0; $i < @p; $i += 2) {
        my $k = $p[$i];
        if (defined $k && $k =~ /^%(\w+)$/) {
            push @o, "spread $1";
            $i--;
            next;
        }
        push @o, "$k=$p[$i + 1]";
    }
    return join ", ", @o;
}
print pairs("a", 1, "%x", "b", 2), "\n";
```

```behavior
parses: yes
```

```output
a=1, spread x, b=2
```

## An exists guard on a hash reached through a reference

Reduced from Desugar::_create_helpers. The container is a scalar holding a reference, so only the op says it is a hash element and not an array element.

```perl
sub helpers {
    my ($h, $q) = @_;
    if ($q eq "+") {
        if (!exists $h->{plus}) { $h->{plus} = 1 }
        $h->{seen} = 2;
    }
    return 1;
}
my %h;
helpers(\%h, "+");
print join(",", sort keys %h), "\n";
```

```behavior
parses: yes
```

```output
plus,seen
```

## Logical assigns into elements

A `//=`, `||=` or `&&=` into a hash or array element stores only when the test says so, and an array grows to the element it vivifies.

```perl
my %h; $h{a} //= 3; $h{b} ||= 4; $h{b} &&= 5; my @a; $a[1] //= 7; print join(",", map {"$_=$h{$_}"} sort keys %h), " ", scalar(@a), " $a[1]\n";
```

```behavior
parses: yes
```

```output
a=3,b=5 2 7
```

## A return under a modifier in an if arm in a loop

The return leaves the sub from inside the loop; when it does not fire the loop runs out.

```perl
sub f { for my $i (1..3) { if ($i > 1) { return "E$i" if $i == $_[0] } } "L" } print f(2), f(9), "\n";
```

```behavior
parses: yes
```

```output
E2L
```

## A ternary with multi-element list arms

Each arm is its whole list: the array takes three values or none, and stays an array a push can grow.

```perl
my $c = 1; my @a = $c ? (1, 2, 3) : (); push @a, 4; my @b = $c ? () : (5, 6); print "@a|", scalar(@b), "\n";
```

```behavior
parses: yes
```

```output
1 2 3 4|0
```

## A signature default with an effect

The default runs only when the argument is absent, so the counter moves once.

```perl
use v5.36; our $c = 0; sub g { $c++; 5 } sub f ($x = g()) { $x + 1 } print f(), f(1), " c=$c\n";
```

```behavior
parses: yes
```

```output
62 c=1
```

## Lexical subs, one calling another

A `my sub` is called by its body; one lexical sub calls another, and a reference to one calls it too.

```perl
use v5.36; my sub a ($x) { $x + 1 } my sub b ($x) { a($x) * 2 } my $r = \&b; print b(1), " ", $r->(2), "\n";
```

```behavior
parses: yes
```

```output
4 6
```

## The count of a list call

The countof idiom counts what the call returns, at run time.

```perl
sub f { (1,2,3) } sub g { () } my $c = () = f(); my $d = () = g(); print "$c $d\n";
```

```behavior
parses: yes
```

```output
3 0
```

## An in-place reverse

perl compiles `@b = reverse @b` to a reverse with no list assign; the array still holds the reversed list.

```perl
my @b = (1, 2, 3); @b = reverse @b; print "@b\n";
```

```behavior
parses: yes
```

```output
3 2 1
```

## A loop Phi stamp decided by the scout

An undef init overwritten by each list element: the Phi's stamp is decided before the body walk, not unstamped after it.

```perl
sub f { my $s; for my $x (@_) { $s = $x } return $s } print f(3, 4, 5), "\n";
```

```behavior
parses: yes
```

```output
5
```

## A foreach over a bare array with a hash store

A bare-declared array filled by push, iterated while the body stores a hash element read after the loop.

```perl
sub f { my %h = (a => 1); my @a; push @a, 1, 2; my $s = ""; for my $x (@a) { $h{a} = 9; $s .= $x } print "$s|$h{a}\n" } f();
```

```behavior
parses: yes
```

```output
12|9
```

## A file lexical read in scalar context from a lexical sub

A file-scope my sub sharing a file array by name; scalar @arr is its count, not its elements.

```perl
use v5.36; my @arr = (1, 2); my sub t { scalar @arr } print t(), "\n";
```

```behavior
parses: yes
```

```output
2
```

## A while inside an if arm of a loop body

A nested while in a guarded arm is walked by the arm walk, so the rest of the arm is kept.

```perl
my $s = 0; my $o = ""; for my $i (1..4) { if ($i > 1) { my $k = 0; while ($k < $i) { $s += $k; $k++ } $o .= $s } } print "$o $s\n";
```

```behavior
parses: yes
```

```output
1410 10
```

## A bare block after a next if

The rest of a loop body after a next if reaches the latch through a bare block.

```perl
my @r; for my $i (1..4) { next if $i % 2; { push @r, $i * 3 } push @r, "x" } print "@r\n";
```

```behavior
parses: yes
```

```output
6 x 12 x
```

## A /ge replacement run once per match

The replacement of s///ge is a body run for each match, seeing that match's capture.

```perl
my $s = "a1b2c"; $s =~ s/(\d)/$1*10/ge; print "$s\n";
```

```behavior
parses: yes
```

```output
a10b20c
```

## A lexical sub callee mapped over @_

A loop over @_ passing the alias to a my sub that only reads it translates; the callee is judged by its body.

```perl
use v5.36; my sub c ($s) { $s =~ s/1/9/; "[$s]" } sub e { join ",", map { c($_) } @_ } my @a = ("a1", "b1"); print e(@a), " @a\n";
```

```behavior
parses: yes
```

```output
[a9],[b9] a1 b1
```

## A while inside a block eval

A while loop in an eval body is walked like any loop; the eval's value is the block's last statement.

```perl
sub f { my $r = eval { my $i = 0; while ($i < 3) { $i++; print "$i\n" } 7 }; print "r=$r\n" } f();
```

```behavior
parses: yes
```

```output
1
2
3
r=7
```

## A break in the rest after a next if

After a next if, the rest of the body holds a last if and a trailing next; the break leaves with the value the rest built.

```perl
my $s=''; for my $i (1..5) { next if $i == 1; $s .= $i; last if $i == 3; next } print "$s\n";
```

```behavior
parses: yes
```

```output
23
```

## A labeled last in an if/else arm

last O in one arm and next in the other: the labeled last leaves the outer loop, not the inner one.

```perl
my $s=''; O: for my $i (1..3) { for my $j (1..3) { $s .= "$i$j "; if ($j == 2) { last O } else { next } } } print "$s\n";
```

```behavior
parses: yes
```

```output
11 12 
```

## Two next blocks before a fall-through

Each if block ending in next reaches the latch on its own edge; the fall-through reaches it on a third.

```perl
my $s=''; for my $i (1..6) { $s .= $i; if ($i == 2) { $s .= "a"; next } if ($i == 4) { $s .= "b"; next } $s .= "-" } print "$s\n";
```

```behavior
parses: yes
```

```output
1-2a3-4b5-6-
```

## Next blocks in a while loop carrying two values

A while loop whose next blocks carry different updates of two variables to the latch.

```perl
my ($s,$n)=('',0); my $i=0; while ($i < 6) { $i++; $n++; if ($i == 2) { $s .= "a"; next } if ($i == 4) { $n += 10; next } $s .= "-" } print "$s $n\n";
```

```behavior
parses: yes
```

```output
-a--- 16
```


## A computed field default, made for each object

A `:param` field whose default is a constructor call. The default runs once for each object built without the argument, and not at all for one built with it.

```perl
use v5.42; use experimental 'class';
my $made = 0;
package Box { sub new ($c) { $made++; bless { n => $made }, $c } sub n ($s) { $s->{n} } }
class K { field $b :param :reader = Box->new; }
my $x = K->new;
my $y = K->new;
my $z = K->new(b => bless { n => 9 }, 'Box');
print $x->b->n, $y->b->n, $z->b->n, " $made\n";
```

```behavior
parses: yes
```

```output
129 2
```

## A closure over a hash field

A method makes a closure that reads its class's hash field. Each call of the method closes over the object it runs on, so two objects answer for their own field.

```perl
use v5.42; use experimental 'class';
class C {
    field %m;
    method add ($k) { $m{$k} = 1 }
    method n { my $in = sub ($k) { exists $m{$k} ? 1 : 0 }; return $in->("a") . $in->("b") }
}
my $x = C->new; my $y = C->new;
$x->add("a"); $y->add("b");
print $x->n, $y->n, "\n";
```

```behavior
parses: yes
```

```output
1001
```

## A field read held across a store

A method keeps a field's value in a lexical, then stores to the field. The lexical holds the value from before the store, and a store's value is the value stored.

```perl
use v5.42; use experimental 'class';
class K {
    field $n = 1;
    method swap { my $old = $n; $n = 5; return "$old$n" }
    method bump { $n = $n + 1 }
}
my $k = K->new;
print $k->swap, " ", $k->bump, "\n";
```

```behavior
parses: yes
```

```output
15 6
```

## A hash element counted in a loop, read after it

A hash element is incremented in a foreach and in a while. The read after each loop sees every increment, not the value from the top of the last pass.

```perl
my @a = (1, 2, 3); my %h = (a => 0);
for my $x (@a) { $h{a}++ }
my $i = 0; my %w = (n => 0);
while ($i < 4) { $w{n}++; $i++ }
print "$h{a} $w{n}\n";
```

```behavior
parses: yes
```

```output
3 4
```

## A loop left by a last, then another loop

A `while (1)` left only by its `last`, a read of what it stored, then a second loop over the same package variable.

```perl
$x = 0;
while (1) { $x = $x + 1; last if $x == 3; }
print $x == 3 ? "ok 2\n" : "not ok 2\n";
$x = 0;
while ($x != 3) { $x = $x + 1; }
print "ok 3 $x\n";
```

```behavior
parses: yes
```

```output
ok 2
ok 3 3
```

## Method calls in a loop over an array filled by push

An array built by push is iterated while calling methods. No call can reach the array, so the loop sees each of its elements in turn.

```perl
package F {
    sub new { bless { n => { a => 1, b => 2, c => 3 } }, shift }
    sub get { $_[0]{n}{$_[1]} }
    sub drop { delete $_[0]{n}{$_[1]} }
}
my $f = F->new; my @dead;
for my $k (sort keys $f->{n}->%*) { push @dead, $k unless $k eq 'b' }
my @got;
for my $d (@dead) { push @got, $f->get($d); $f->drop($d) }
print "@got ", join(",", sort keys $f->{n}->%*), "\n";
```

```behavior
parses: yes
```

```output
1 3 b
```

## Nested loops over other lists inside a pushed array

The outer list is filled by push; the inner loops walk the lists each element names.

```perl
my %in = (a => [[1, 2], 3], b => [4]); my @dead; push @dead, qw(a b);
my @seen;
for my $d (@dead) {
    for my $i ($in{$d}->@*) {
        if (ref $i) { for my $e ($i->@*) { push @seen, "$d$e" } }
        else { push @seen, "$d$i" }
    }
}
print "@seen\n";
```

```behavior
parses: yes
```

```output
a1 a2 a3 b4
```

## A guarded defined-or store over an array filled by push

A hash element is filled from another hash, only where the key exists and the element is not yet defined.

```perl
my @k; push @k, qw(a b c);
my %ann = (a => 1, c => 3); my %s = (c => 9);
for my $k (@k) { $s{$k} //= $ann{$k} if exists $ann{$k} }
print join(",", map { "$_=$s{$_}" } sort keys %s), "\n";
```

```behavior
parses: yes
```

```output
a=1,c=9
```

## A method call returned last, in the caller's context

A method returns another method's list. A list caller gets the list and a scalar caller what the inner method gives in scalar context, here its count.

```perl
use v5.42; use experimental 'class';
class C {
    field $kids :param = [];
    method children { $kids }
    method walk_all ($cb) {
        my @results; my @stack = ($self);
        while (@stack) { my $node = pop @stack; push @results, $cb->($node); push @stack, $node->children()->@*; }
        return @results;
    }
    method leaves { return $self->walk_all(sub ($n) { return $n }) }
}
my $c = C->new(kids => [C->new, C->new]);
my @l = $c->leaves; my $n = $c->leaves;
print scalar(@l), " $n\n";
```

```behavior
parses: yes
```

```output
3 3
```

## The count of an array passed as an argument

`scalar(@a)` among a call's arguments is one value, the count, for an array assigned a list and one filled by push.

```perl
sub new { my ($c, %o) = @_; return $o{ix} }
my @a = (1, 2, 3); my @b; push @b, 4, 5;
print main->new(ix => scalar(@a)), main->new(ix => scalar(@b)), "\n";
```

```behavior
parses: yes
```

```output
32
```

## A closure over its sub's own parameter

A sub hands another a closure that reads the first sub's signature parameter. Each call closes over its own.

```perl
use v5.42;
sub walk ($cb) { join ",", grep { defined } map { $cb->($_) } (1, 2, 3) }
sub only ($want) { walk(sub ($n) { $n == $want ? $n : undef }) }
print only(2), only(3), "\n";
```

```behavior
parses: yes
```

```output
23
```

## A call returned in one arm, a constant in the other

One path returns a call's list, the other a constant. The call runs in the caller's context: a list caller gets the list, a scalar caller the call's scalar value.

```perl
sub g { return (4, 5, 6) }
sub f { my ($x) = @_; if ($x) { return g(); } return 7; }
my @a = f(1); my $s = f(1); my $t = f(0);
print scalar(@a), $s, $t, "\n";
```

```behavior
parses: yes
```

```output
367
```

## A closure fills a list its sub drains in a loop

A callback pushes onto a list its sub declares; each pass of an outer loop drains the list with nested loops and calls, then clears it. The list is private apart from that closure, which only pushes, and it is the same array in both.

```perl
sub f { my @pending; my $commit = sub { push @pending, $_[0] }; my $out = "";
  for my $pos (1 .. 3) { $commit->($pos); $commit->($pos * 10) if $pos == 2;
    if (@pending) { for my $s (@pending) { for my $k (1 .. 2) { $out .= length($s) } $out .= $s } @pending = () } $out .= "|" }
  return $out }
print f(), "\n";
```

```behavior
parses: yes
```

```output
111|1122220|113|
```

## A closure pushes onto its sub's array

The sub reads the array after the closure's calls, and clears it before them. The closure and the sub share one array.

```perl
sub f { my @p = (5); my $c = sub { push @p, $_[0] }; $c->(1); $c->(2); my $a = "@p"; @p = (); $c->(3); return "$a/@p" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
5 1 2/3
```

## A closure grows the list its sub iterates

A closure called from a foreach body pushes onto the array being iterated. Perl reads the length on every pass, so the new elements get passes too.

```perl
sub f { my @p = (1); my $add = sub { push @p, $_[0] + 1 if $_[0] < 4 }; my $out = ""; for my $x (@p) { $add->($x); $out .= $x } return $out }
print f(), "\n";
```

```behavior
parses: yes
```

```output
1234
```

## A //= into a hash a closure captures

The closure defaults an element of a hash its sub declares. Its second call finds the first call's value.

```perl
sub g { my %h; my $f = sub { $h{$_[0]} //= $_[1] }; return join " ", $f->("a", 1), $f->("a", 2), $f->("b", 3) }
print g(), "\n";
```

```behavior
parses: yes
```

```output
1 1 3
```

## A recursive closure stored after it is made

The variable is declared, then assigned the closure that calls itself through it.

```perl
sub f { my $w; $w = sub { my $n = shift; return $n <= 0 ? 0 : $n + $w->($n - 1) }; return $w->(3) }
print f(), "\n";
```

```behavior
parses: yes
```

```output
6
```

## A //= through a captured reference in a recursive closure

The element belongs to the referent, which the closure and its maker share.

```perl
use v5.38; sub collect ($tree, $dv) { my $walk; $walk = sub ($node) { return unless ref $node; $dv->{$node->{name}} //= 1 if exists $node->{name}; for my $k ($node->{kids}->@*) { $walk->($k) } }; $walk->($tree); return join ",", sort keys %$dv }
print collect({ kids => [{ name => 'a', kids => [] }, { name => 'b', kids => [{ name => 'a', kids => [] }] }] }, { z => 0 }), "\n";
```

```behavior
parses: yes
```

```output
a,b,z
```

## A try whose catch rethrows, inside an if arm

The body merges two values through a method that may die; the catch rethrows with context.

```perl
use v5.42; no warnings;
package S { sub new { bless {}, shift } sub add { my ($s, $a, $b) = @_; die "clash\n" if $a eq $b; return "$a$b" } }
sub merge ($s, $x, $y) {
    my $out = "none";
    if (defined $x) {
        my $merged;
        try { $merged = $s->add($x, $y); } catch ($e) { die "Ambiguity for '$x': $e"; }
        $out = $merged;
    }
    return $out;
}
my $s = S->new;
print merge($s, "a", "b"), " ", merge($s, undef, "b"), " ", (eval { merge($s, "a", "a") } // "died: $@");
```

```behavior
parses: yes
```

```output
ab none died: Ambiguity for 'a': clash
```

## A try whose catch handles, leaving $@ alone

try/catch does not touch $@ outside it.

```perl
use v5.42; no warnings;
sub g ($x) { die "bad $x\n" if $x > 1; return $x }
sub h ($x) { my $r = "n"; try { g($x); } catch ($e) { chomp $e; $r = "c:$e"; } return $r }
$@ = "before";
print h(1), " ", h(2), " [$@]\n";
```

```behavior
parses: yes
```

```output
n c:bad 2 [before]
```

## A return after a next in a while body

One arm moves on with next, another returns. The arm that goes round must not be taken for the exit.

```perl
use v5.42;
sub find ($n) {
    my $cur = $n;
    while (defined $cur) {
        if (ref $cur eq 'ARRAY') { return $cur->[0] eq 'x' ? 'found' : 'other' }
        if (ref $cur eq 'HASH') { $cur = $cur->{next}; next; }
        return 'stop';
    }
    return 'end';
}
print find({ next => { next => ['x'] } }), " ", find({ next => \1 }), " ", find({ next => undef }), "\n";
```

```behavior
parses: yes
```

```output
found stop end
```

## A guarded return in a while that declares its variable

The condition declares `my $next`, which wraps the body in a block of its own.

```perl
my %PARENT = (a => 'b', b => 'c', c => 'd'); my %cache;
sub is_sub { my ($child, $parent) = @_; my $current = $child;
  while (my $next = $PARENT{$current}) { if ($next eq $parent) { $cache{"$child$parent"} = 1; return 1 } $current = $next }
  $cache{"$child$parent"} = 0; return 0 }
print is_sub('a', 'c'), is_sub('a', 'x'), is_sub('c', 'd'), " ", join(",", map { "$_=$cache{$_}" } sort keys %cache), "\n";
```

```behavior
parses: yes
```

```output
101 ac=1,ax=0,cd=1
```

## A pushed array drained and cleared in an arm of a loop

The array is carried by the loop, and a foreach over it runs inside an arm that then clears it.

```perl
sub f { my @p; my $out = ""; for my $pos (0 .. 5) { push @p, $pos if $pos % 2; if (@p > 1) { for my $s (@p) { $out .= $s } $out .= "|"; @p = (); } } return "$out @p" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
13| 5
```

## A method that ends by clearing its field aggregates

The value of the clearing assignment is the method's return value.

```perl
use v5.42; use experimental 'class';
class K { field %h = (a => 1, b => 2); field @l = (1, 2, 3);
  method reset_h { %h = () } method reset_l { @l = (9) } method n { scalar(keys %h) . scalar(@l) } }
my $k = K->new; my $a = $k->reset_h; my @b = $k->reset_l; print $a, scalar(@b), $k->n, "\n";
```

```behavior
parses: yes
```

```output
0101
```

## An if/else ending a sub, an arm storing then yielding a constant

The sub has a signature, and its last statement is an if/else whose arm stores a hash element and then yields a constant. Each call returns its arm's constant.

```perl
use v5.42; no warnings;
my %h;
sub g ($k, $x) { if ($k) { 1 } else { $h{$k} = 3; 2 } }
print g(1, "X"), g(0, "Y"), " $h{0}\n";
```

```behavior
parses: yes
```

```output
12 3
```

## An if/else ending a sub, each arm ending in an if

Each arm stores into a hash and then runs an `if` without an else. The sub yields the inner if's value: the push count, or the false condition.

```perl
use v5.42; no warnings;
my %c;
sub g ($k, $v, $e, $p, $ag) {
    if (exists $c{$k}) { $c{$k} .= $v; if ($e == $p && $ag) { push $ag->@*, 1 } }
    else { $c{$k} = $v; if ($e == $p && $ag) { push $ag->@*, 2 } }
}
my @ag;
print join("|", map { $_ // "u" } scalar(g("a", "x", 1, 1, \@ag)), scalar(g("a", "y", 1, 2, \@ag)), scalar(g("c", "w", 2, 2, \@ag))), " $c{a}\n";
```

```behavior
parses: yes
```

```output
1||2 xy
```

## A try in an if/else arm, after an early return

The catch dies, so the try has no join of its own; the arm goes on to the if/else's join, whose value the sub returns.

```perl
use v5.42; no warnings;
my %c; $c{a} = 1;
sub f { 1 }
sub g ($k) { return if $k eq "z"; if (exists $c{$k}) { try { f() } catch ($x) { die "A: $x" } 1 } else { 2 } }
print g("a"), g("b"), "[", scalar(g("z")) // "u", "]\n";
```

```behavior
parses: yes
```

```output
12[u]
```

## A ternary argument passes its variables by alias

The callee writes `$_[1]`, which is the second variable of the arm the ternary chose.

```perl
sub g { $_[1] = 42 }
my $c = 1; my $s = 5; my $t = 6;
g($c ? ($s, $t) : ());
print "$s $t\n";
```

```behavior
parses: yes
```

```output
5 42
```

## A method call's argument is an alias

The method writes `$_[1]`, its first argument after the invocant, and the caller's variable changes.

```perl
package O { sub new { bless {}, shift } sub m { $_[1] = 9 } }
sub f { my $o = O->new; my $x = 1; $o->m($x); return $x }
print f(), "\n";
```

```behavior
parses: yes
```

```output
9
```

## Optional pairs as a method call's arguments

Each pair is passed only when its value is defined.

```perl
package K { sub new { shift; bless {@_}, "K" } }
sub f { my ($s, $p) = @_; my $o = K->new(name => "n", (defined $s ? (superclass => $s) : ()), (defined $p ? (parent => $p) : ())); return join ",", map { "$_=$o->{$_}" } sort keys %$o }
print f("S", undef), " ", f(undef, "P"), "\n";
```

```behavior
parses: yes
```

```output
name=n,superclass=S name=n,parent=P
```

## A sub reads, clears and refills an array its closure pushes onto

The read keeps the array as it stood; the clear lands between the calls.

```perl
sub f { my @p = (5); my $c = sub { push @p, $_[0] }; $c->(1); $c->(2); my $a = "@p"; @p = (); $c->(3); return "$a/@p" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
5 1 2/3
```

## A sub reads a hash between its closure's stores

Each `keys` sees the hash as it stood at that point.

```perl
sub f { my %h = (a => 1); my $c = sub { $h{$_[0]} = 1 }; my @k = sort keys %h; $c->("b"); my @l = sort keys %h; %h = (); $c->("c"); return join ",", @k, "|", @l, "|", sort keys %h }
print f(), "\n";
```

```behavior
parses: yes
```

```output
a,|,a,b,|,c
```

## A closure bound once, called on a foreach iterator

The closure's value is kept. Its body holds no alias to the iterator, so the loop lowers.

```perl
use v5.42;
my @a = (1, 2);
my $g = sub ($x, $y) { $x + $y };
my @r;
for my $i (@a) { my $v = $g->($i, 1); push @r, $v }
print "@a @r\n";
```

```behavior
parses: yes
```

```output
1 2 2 3
```

## A variable declared in a while condition, passed to a call

The condition declares `my $n = shift @w` and the body passes `$n` to a sub. Each pass stores the new value before the body reads it.

```perl
sub g { "<$_[0]>" }
sub f { my @w = (1, 2); my $s = ""; while (my $n = shift @w) { $s .= g($n) } $s }
print f(), "\n";
```

```behavior
parses: yes
```

```output
<1><2>
```

## A my declared on the right of &&

The variable declared in the condition is undef where the left side was false.

```perl
my %h = (a => { v => 5 });
sub f { my ($k, $on) = @_; my $r = "none"; if ($on && (my $x = $h{$k})) { $r = $x->{v} } return $r }
print f("a", 1), f("b", 1), f("a", 0), "\n";
```

```behavior
parses: yes
```

```output
5nonenone
```

## An aggregate field whose default holds references

The default is the whole list, not its last item.

```perl
use v5.42; use experimental 'class';
class K { field %items = (r => { 7 => "V" }, s => [1, 2]); method g { $items{r}{7} . scalar($items{s}->@*) . join(",", sort keys %items) } }
print K->new->g, "\n";
```

```behavior
parses: yes
```

```output
V2r,s
```

## A read at the top of a pass, stored later in it

The character is read before the position moves, and the position is passed to a call.

```perl
sub g { $_[1] + 2 }
sub run { my ($in) = @_; my $pos = 0; my $out = ""; while ($pos < length $in) { my $c = substr($in, $pos, 1); if ($c eq "@") { $pos = g($in, $pos); next } $out .= $c; $pos++ } return $out }
print run("ab\@xcd"), "\n";
```

```behavior
parses: yes
```

```output
abcd
```

## An arm that loops before it nexts, beside a last

The arm runs an inner loop and then continues the outer one; the arm beside it leaves.

```perl
sub run { my ($in) = @_; my $pos = 0; my @err; my $out = "";
  while ($pos < length $in) {
    my $c = substr($in, $pos, 1);
    if ($c eq "@") {
      if (@err < 5) { push @err, $pos; my $s = $pos + 2; if ($s < length $in) { for my $k (1 .. 2) { $out .= "<$k>" } $pos = $s; next } }
      last;
    }
    $out .= $c; $pos++;
  }
  return "$out|@err" }
print run("ab\@xcd\@yz"), " ", run("ab\@x"), "\n";
```

```behavior
parses: yes
```

```output
ab<1><2>cd<1><2>z|2 6 ab|2
```

## An eval body that writes an outer lexical, then dies

The store made before the die survives it.

```perl
sub f { my $n = 0; eval { for my $x (@_) { $n = $x; die "d\n" if $x eq "b" } }; return $n }
print f("a", "b", "c"), "\n";
```

```behavior
parses: yes
```

```output
b
```

## A try body that writes an outer lexical beside a catch that goes on

After the die the variable holds what the body stored by then.

```perl
use v5.42; no warnings;
sub f ($d) { my $x = 0; try { $x = 1; die "no\n" if $d; $x = 3 } catch ($e) { print "c" } return $x }
print f(0), f(1), "\n";
```

```behavior
parses: yes
```

```output
c31
```

## A sorted array whose iterator a method writes

The method writes `$_[1]`, which is the element the foreach aliases.

```perl
package O { sub m { $_[1] = uc $_[1] if $_[1] eq "b" } }
my @n = sort qw(c b a); for my $x (@n) { O->m($x) } print "@n\n";
```

```behavior
parses: yes
```

```output
a B c
```

## A slice of an array made in a loop body

The array is fresh each pass and reaches the slice through a merge.

```perl
sub f { my %idom = (a => 1, b => 2, c => 3); my $out = "";
  for my $k (qw(x y)) { my @p = grep { exists $idom{$_} } qw(a b c); next unless @p; my $n = $p[0]; for my $q (@p[1 .. $#p]) { $n .= $q } $out .= "$k$n " }
  $out }
print f(), "\n";
```

```behavior
parses: yes
```

```output
xabc yabc 
```

## A slice of a dereferenced array and hash

A slice through a reference keeps its brackets: `$r->@[...]` and `$h->@{...}`.

```perl
use v5.42;
sub f ($r, $h) { my @a = $r->@[1, 2]; my @b = $h->@{qw(x y)}; return "@a|@b" }
print f([5, 6, 7], { x => 1, y => 2 }), "\n";
```

```behavior
parses: yes
```

```output
6 7|1 2
```

## A slice of an array field

A method slices its own array field.

```perl
use v5.42; use experimental 'class';
class K { field @f = (4, 5, 6); method s { my @x = @f[0, 2]; "@x" } }
print K->new->s, "\n";
```

```behavior
parses: yes
```

```output
4 6
```

## A sort block reading a hash of its sub

The comparator reads an aggregate its enclosing sub filled.

```perl
sub order { my @blocks = @_; my %rpo; my $i = 0; $rpo{$_} = $i++ for reverse @blocks; return join ",", sort { $rpo{$a} <=> $rpo{$b} } @blocks }
print order(qw(x y z)), " ", order(qw(p q)), "\n";
```

```behavior
parses: yes
```

```output
z,y,x q,p
```

## An anonymous sub with a slurpy parameter

The anon sub takes a leading scalar and the rest of its arguments as an array.

```perl
use v5.42;
sub f { my @seen; my $mk = sub ($id, @rest) { push @seen, "$id:@rest"; return scalar @rest }; my $n = $mk->(1, 2, 3) + $mk->(4); return "$n @seen" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
2 1:2 3 4:
```

## A slice of a referenced field, grepped

grep aliases its list, so perl flags the slice modifiable; it is still a postfix slice.

```perl
use v5.42; use experimental 'class';
class K { field $r = [3, 4, 5, 6]; method s { my @x = grep { $_ > 3 } $r->@[0 .. $#{ $r } - 1]; "@x" } }
print K->new->s, "\n";
```

```behavior
parses: yes
```

```output
4 5
```

## A list assign of parameters a call also takes

Parameters passed to a call live in memory; so do targets passed on to one.

```perl
use v5.42; package O { sub m { $_[1] } }
sub f ($l, $r, $v) { O->m($l); O->m($r); my ($c, $j); if ($v) { ($c, $j) = ($l, $r) } else { ($c, $j) = ($r, $l) } O->m($c, $j); return "$c>$j" }
print f(1, 2, 1), f(1, 2, 0), "\n";
```

```behavior
parses: yes
```

```output
1>22>1
```

## A list assign of element reads, the container written after

The targets keep the values read at the assign.

```perl
sub f { my $r = [[1, 2]]; my ($lv, $val) = ($r->[0][0], $r->[0][1]); $r->[0][0] = 9; return "$lv $val $r->[0][0]" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
1 2 9
```

## A list assign from a call into declared scalars

The call has no positions, but the targets hold what it returned.

```perl
sub g { (5, 2) }
sub f { my ($lo, $used); ($lo, $used) = g(); $used += 1; "$lo $used" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
5 3
```

## One declared scalar from a call, in an arm

`($lo) = g()` takes the first element, not the list.

```perl
sub g { (5, 2) }
sub f { my $lo = 0; if ($_[0]) { ($lo) = g(); } "$lo" }
print f(1), f(0), "\n";
```

```behavior
parses: yes
```

```output
50
```

## A list assign from a call in one arm, a list in the other, inside a loop

Both arms assign the pair the loop then reads.

```perl
sub esc { return (ord($_[0][$_[1]]) + 100, 1) }
sub f {
    my @chars = split //, $_[0];
    my @ranges; my $j = 0;
    while ($j <= $#chars) {
        my $cc = $chars[$j];
        last if $cc eq ']';
        my ($lo, $lo_used);
        if ($cc eq '\\') { ($lo, $lo_used) = esc(\@chars, $j + 1); $lo_used += 1 }
        else { ($lo, $lo_used) = (ord($cc), 1) }
        my $k = $j + $lo_used;
        if (($chars[$k] // '') eq '-') { push @ranges, "$lo-" . ord($chars[$k + 1]); $j = $k + 2; next }
        push @ranges, $lo;
        $j = $k;
    }
    return "@ranges";
}
print f('a\\nb-d]'), "\n";
```

```behavior
parses: yes
```

```output
97 210 98-100
```

## A split array passed by reference and pushed

The array a split fills is a container its reference and push both reach.

```perl
sub g { scalar @{$_[0]} }
sub f { my @c = split /,/, $_[0]; push @c, "z"; my $n = g(\@c); "$n @c" }
print f("a,b"), "\n";
```

```behavior
parses: yes
```

```output
3 a b z
```

## A catch that leaves the loop

A `last` in the catch block leaves the loop the try sits in.

```perl
use v5.42; no warnings;
sub g { die "no\n" if $_[0] == 3; return $_[0] * 2 }
sub f { my @out; my $ok = 1; for my $s (@_) { my $c; try { $c = g($s) } catch ($e) { $ok = 0; last } push @out, $c } return "$ok:@out" }
print f(1, 2, 3, 4), " ", f(1, 2), "\n";
```

```behavior
parses: yes
```

```output
0:2 4 1:2 4
```

## A catch that goes round the loop again

A `next` in the catch block skips the rest of the pass.

```perl
use v5.42; no warnings;
sub g { die "no\n" if $_[0] == 3; return $_[0] * 2 }
sub f { my @out; my $bad = 0; for my $s (@_) { my $c; try { $c = g($s) } catch ($e) { $bad++; next } push @out, $c } return "$bad:@out" }
print f(1, 2, 3, 4), "\n";
```

```behavior
parses: yes
```

```output
1:2 4 8
```

## A catch that returns from inside a loop

The catch names no error; the `$@` read where the eval ends has no reader.

```perl
use v5.42; no warnings;
sub g { die "no\n" if $_[0] == 3; return $_[0] * 2 }
sub f { my @out; for my $s (@_) { my $c; try { $c = g($s) } catch ($e) { return "R@out" } push @out, $c } return "@out" }
print f(1, 2, 3, 4), " ", f(1, 2), "\n";
```

```behavior
parses: yes
```

```output
R2 4 2 4
```

## An if without else that stores and returns, ending a sub

The nested if is a short-circuit whose arm returns; the path that skipped it yields the condition.

```perl
my %t;
sub f { my ($c, $a, $b) = @_; if ($c) { if ($a && $b) { $t{$b} = $a; return } } }
my @r = map { scalar(f(@$_)) // "u" } [1,"P",3],[1,"P",0],[1,"",4],[0,1,1];
my @l = f(1,"Q",0);
print "@r|", scalar(@l), "|", join(",", map {"$_=$t{$_}"} sort keys %t), "\n";
```

```behavior
parses: yes
```

```output
u 0  0|1|3=P
```

## A phi var-table update, guarded by returns

Early returns guard a method-call chain; the last if stores into nested hashes and returns.

```perl
package N { sub new { bless { o => $_[1], i => $_[2], id => $_[3] }, $_[0] } sub operation { $_[0]{o} } sub inputs { $_[0]{i} } sub id { $_[0]{id} } }
sub upd { my ($self, $phi, $ref) = @_; my $inputs = $phi->inputs; return unless defined $inputs && @$inputs; my $init = $inputs->[0]; return unless defined $init;
  if ($init->operation eq 'LexicalAccess') { my $vd = $init->inputs->[0]; if (defined $vd && $vd->operation eq 'VarDecl') { $self->{t}{ $vd->id } = $ref; $self->{p}{ $phi->id } = $vd->id; return } } }
my $s = {}; upd($s, N->new("Phi", [N->new("LexicalAccess", [N->new("VarDecl", [], 5)])], 9), "R"); upd($s, N->new("Phi", [N->new("LexicalAccess", [undef])], 3), "Q"); upd($s, N->new("Phi", [], 4), "Z");
print join(",", map { "$_=$s->{t}{$_}" } sort keys %{$s->{t}}), " ", join(",", %{$s->{p}}), "\n";
```

```behavior
parses: yes
```

```output
5=R 9,5
```

## A local hash element for the rest of a sub

A recursion guard: the element is set for the callee and gone once the sub returns.

```perl
sub h { my $s = shift; join ",", map { "$_=" . (ref $s->{$_} ? "{" . join("", sort keys %{$s->{$_}}) . "}" : $s->{$_} // "u") } sort keys %$s }
sub f { my ($self, $n) = @_; local $self->{c} = { ($self->{c} // {})->%*, $n => 1 }; return h($self) }
my $s = { a => 1 }; print f($s, "x"), " | ", h($s), "\n";
```

```behavior
parses: yes
```

```output
a=1,c={x} | a=1
```

## A local hash element in an if block

Restored at the end of the block, so a read after it sees the old value.

```perl
sub h { my $s = shift; join ",", map { "$_=" . ($s->{$_} // "u") } sort keys %$s }
sub f { my ($self, $n) = @_; my $r = ""; if ($n) { local $self->{c} = $n; $r = h($self) } return "$r / " . h($self) }
my $s = { a => 1, c => 0 }; print f($s, "x"), " | ", f($s, ""), " | ", h($s), "\n";
```

```behavior
parses: yes
```

```output
a=1,c=x / a=1,c=0 |  / a=1,c=0 | a=1,c=0
```

## A local on a key that did not exist

The restore deletes the key again.

```perl
sub f { my ($self) = @_; my $r = ""; { local $self->{k} = 5; $r = join ",", sort keys %$self } return "$r / " . join(",", sort keys %$self) }
print f({ a => 1 }), "\n";
```

```behavior
parses: yes
```

```output
a,k / a
```

## A package local in an if arm

The arm restores the package variable at its end, before the call after the if.

```perl
our $g = 1; sub g { "g=$g" }
sub f { my $r = ""; if ($_[0]) { local $g = 2; $r = g() } return "$r " . g() }
print f(1), " | ", f(0), " | $g\n";
```

```behavior
parses: yes
```

```output
g=2 g=1 |  g=1 | 1
```

## An array rewritten in two ifs, then iterated

Each if may replace the array with a rewritten copy; the merges are arrays, and the copies read the arm-local array where they stand.

```perl
sub f { my @lines; push @lines, "a", "b";
  if ($_[0]) { my @n; for my $l (@lines) { push @n, uc $l } @lines = @n }
  if ($_[1]) { my @n; for my $l (@lines) { push @n, "$l$l" } @lines = @n }
  my $s = ""; for my $l (@lines) { $s .= $l } return $s }
print f(1, 0), f(0, 1), f(1, 1), f(0, 0), "\n";
```

```behavior
parses: yes
```

```output
ABaabbAABBab
```

## Two sibling arrays of one name

A `my @n` in each of two ifs: two arrays.

```perl
sub f { my $s = ""; if ($_[0]) { my @n; push @n, 1; $s .= "@n;" } if ($_[1]) { my @n; push @n, 2; $s .= "@n;" } $s }
print f(1, 1), f(0, 1), "\n";
```

```behavior
parses: yes
```

```output
1;2;2;
```

## A closure array fresh on each call of its sub

The sub declares the array its closure pushes onto; each call starts empty.

```perl
sub mk { my @p; my $c = sub { push @p, $_[0] }; $c->(1); $c->(2); return "@p" }
print mk(), "|", mk(), "\n";
```

```behavior
parses: yes
```

```output
1 2|1 2
```

## A callee changes the iterated element in place

The iterator is an alias: a read after the call sees the changed element.

```perl
sub g { $_[0][$_[1]] = $_[0][$_[1]] . "!" }
sub f { my $l = [qw(a b c)]; my $s = ""; my $i = 0; for my $x (@$l) { g($l, $i++); $s .= $x } "$s|@$l" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
a!b!c!|a! b! c!
```

## A callee shifts the list under the iterator

The alias stays on its element when the elements move.

```perl
sub g { shift @{$_[0]} }
sub f { my $l = [qw(a b c d)]; my $s = ""; for my $x (@$l) { $s .= $x; g($l); $s .= $x . ";" } "$s|@$l" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
aa;cc;|c d
```

## A callee writes the iterator through @_

Passed on, the iterator is the element itself.

```perl
sub g { $_[0] = uc $_[0] }
sub f { my $l = [qw(a b)]; my $s = ""; for my $x (@$l) { g($x); $s .= $x } "$s|@$l" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
AB|A B
```

## A hole the body fills is seen through the alias

The alias of a missing element reads it lazily; nothing is created by iterating.

```perl
sub f { my @a; $a[1] = 1; my $s = ""; for my $x (@a) { $a[0] = 5; $s .= $x // "u" } print $s, (exists $a[0] ? "e" : "n"), "\n" }
f();
```

```behavior
parses: yes
```

```output
51e
```

## A callee returning a reference to the iterator over a list a call made

The reference the callee hands back is to the element the iterator aliases.

```perl
package S { sub new { bless { n => $_[1] }, $_[0] } sub name { $_[0]{n} } }
package C { sub new { bless {}, shift } sub subs { (S->new("a"), S->new("b"), S->new("a")) } }
sub root { my ($s) = @_; return \$_[0] }
sub f { my ($cls) = @_; my $reg = { subs => [] };
  for my $s ($cls->subs) { my $sname = $s->name; next if grep { ($_->{name} // '') eq $sname } @{ $reg->{subs} }; my $b = root($s); push @{ $reg->{subs} }, { name => $sname, same => ($$b == $s ? 1 : 0) } }
  join ",", map { "$_->{name}:$_->{same}" } @{ $reg->{subs} } }
print f(C->new), "\n";
```

```behavior
parses: yes
```

```output
a:1,b:1
```

## The keys of a referenced hash read before a store

The keys are a copy taken where they are read.

```perl
sub f { my $h = {a=>1}; my $k = join ",", sort keys %$h; $h->{b} = 2; return $k }
print f(), "\n";
```

```behavior
parses: yes
```

```output
a
```

## A nested loop that writes the list the outer loop walks

The outer iterator reads each element where the body reads it, after the inner loop wrote the earlier ones.

```perl
sub f { my @a; push @a, 1, 2; my $s = "";
  for my $x (@a) { $s .= $x; $_ = 0 for @a }
  return "$s|@a" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
10|0 0
```

## A carried read between two stores through a reference

The store through the reference is seen by the iterator read between the two stores.

```perl
sub f { my @a = (1,2); my $r = \@a; my $s = "";
  for my $x (@a) { $r->[0] = 7; $s .= $x; $r->[0] = 8 }
  return "$s|@a" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
72|8 2
```

## An array element passed to a callee that writes it

Arguments are passed by alias: the callee writes the element, and a later read of the whole array sees it.

```perl
sub g { $_[0] = 5 }
sub f { my @n = (1, 2); my $s = "@n"; g($n[0]); g($_) for @n[1 .. 1]; return "$s|@n" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
1 2|5 5
```

## The implicit $_ over an array, passed to a callee that writes it

The topic is the element itself, so the callee writes into the array.

```perl
sub g { $_[0] = $_[0] * 10 }
sub f { my @n = (1, 2); g($_) for @n; return "@n" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
10 20
```

## An inner loop over an element of a referenced array that never reads its iterator

The pass binds nothing the body reads; the loop still counts the elements.

```perl
sub set { my ($c, $p) = @_; push $c->[$p]->@*, [1, undef, 2] }
sub f { my @chart = map { [] } 0 .. 2; my $n = 0;
  for my $pos (0 .. 2) { set(\@chart, $pos);
    if ($ENV{P} // 1) { for my $oh ($chart[$pos]->@*) { $n++ } }
    $chart[$pos - 1] = [] if $pos > 1 }
  return $n }
print f(), "\n";
```

```behavior
parses: yes
```

```output
3
```

## A list built after a loop from a scalar passed to a call

The read after the loop sees the memory the loop leaves with, so the list is declared after the loop.

```perl
package N { sub new { my ($c, $n, @k) = @_; bless { n => $n, k => [@k] }, $c } sub kids { $_[0]{k} } sub n { $_[0]{n} } }
sub vals { ({ a => 1 }, [2], { b => 1 }) }
sub f { my ($ctx) = @_; my @stmts;
  for my $val (vals($ctx)) {
    if (ref($val) eq 'ARRAY') { } elsif (ref($val) eq 'HASH' && exists $val->{a}) { push @stmts, $val } }
  my @walk = ($ctx); my $s = "";
  while (my $node = pop @walk) { $s .= $node->n; push @walk, $node->kids->@* }
  return $s . scalar(@stmts) }
print f(N->new("a", N->new("b"))), "\n";
```

```behavior
parses: yes
```

```output
ab1
```

## A callee reads the topic of a foreach, a grep and a range by name

Each pass aliases `$_` to its element (a fresh value for a range), so a callee that matches against it sees the element.

```perl
sub is_x { /x/ } sub show { print $_ }
sub f { my @a = qw(ax b xc); my @g = grep { is_x() } @a; show() for @a; show() for 1 .. 2; return " @g" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
axbxc12 ax xc
```

## A callee writes the topic of a foreach by name

The write lands in the element the topic aliases, and the topic is restored after the loop.

```perl
sub bump { $_ .= "!" }
sub f { my @a = (1, 2); $_ = "top"; bump() for @a; return "$_|@a" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
top|1! 2!
```

## A method on each element of an array the sub filled by push

The topic is the element; a private array the callee cannot reach otherwise.

```perl
package N { sub new { bless { s => $_[1] }, $_[0] } sub set_stamp { $_[0]{s} = $_[1] } sub s { $_[0]{s} // "u" } }
sub f { my @stale; push @stale, N->new(1), N->new(2); $_->set_stamp(undef) for @stale; return join ",", map { $_->s } @stale }
print f(), "\n";
```

```behavior
parses: yes
```

```output
u,u
```

## A foreach, a grep and a call over a ternary list arm

The ternary is a list slice where it is indexed, and a list slice yields the elements themselves.

```perl
sub g { $_[0] = 9; scalar @_ } sub ok1 { $_ > 1 }
sub f { my ($x, $c) = @_; my $s = "";
  for my $e ($c ? @$x : ()) { $s .= $e }
  my $k = join ",", grep { ok1() } ($c ? @$x : ());
  my $n = g($c ? @$x : ());
  return "$s|$k|$n|@$x" }
print f([1, 2, 3], 1), " ", f([4], 0), "\n";
```

```behavior
parses: yes
```

```output
123|2,3|3|9 2 3 ||1|4
```

## A replacement that is one variable

A lone lexical is the replacement value; a lone capture is the substitution's own, not an earlier match's.

```perl
sub f { my ($y) = @_; my $u = "ab"; $u =~ s/a/$y/;
  my $t = "QQ"; $t =~ /(Q)/; my $w = "ayb"; $w =~ s/(y)/$1/;
  my $v = "sv_2mortal(x)"; $v =~ s/^sv_2mortal\((.+)\)$/$1/;
  return "$u $w $v" }
print f("Z"), "\n";
```

```behavior
parses: yes
```

```output
Zb ayb x
```

## A capture after a match on the right of an and

The match ran whenever the guarded body runs, so the body reads its capture.

```perl
sub f { my ($v) = @_; if (defined $v && $v =~ /^%\$(\w+)$/) { return $1 } return "-" }
print f(q{%$abc}), f("x"), f(undef), "\n";
```

```behavior
parses: yes
```

```output
abc--
```

## A callee reading the topic over lists a builtin made

A list from values or sort has no holes to guard; the topic is aliased to each element.

```perl
package N { sub new { bless { i => $_[1] }, $_[0] } sub id { $_[0]{i} } }
sub f { my %c = (a => N->new(1), b => N->new(2)); my %m; my @f = values %c; $m{ $_->id } = $_ for @f;
  my $s = ""; sub g { $_ } $s .= g() for sort keys %m; return $s }
print f(), "\n";
```

```behavior
parses: yes
```

```output
12
```

## A callee reference to the iterator over a named array or a grep result

The pass reads its element through a reference, so a reference the callee hands back is the element.

```perl
sub k { return \$_[0] } sub g { (1, 2, 3) }
sub f { my @a = g(); my $r; for my $x (@a) { $r = k($x) } $$r = 5;
  my @b = grep { $_ > 1 } g(); my $q; for my $x (@b) { ($q) = k($x) } $$q = 7; return "@a|@b" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
1 2 5|2 7
```

## A written iterator walked along a chain over a private list

No call can reach the private list, so the write-back is the alias.

```perl
package N { sub new { bless { id => $_[1], prev => $_[2] }, $_[0] } sub prev { $_[0]{prev} } sub id { $_[0]{id} } }
sub f { my ($ret) = @_; my @chain; my %seen; my @seeds = grep { defined } ($ret->prev);
  for my $ctrl (@seeds) { while (defined $ctrl) { last if $seen{ $ctrl->id }++; push @chain, $ctrl->id; $ctrl = $ctrl->prev } }
  return "@chain|" . scalar(@seeds) }
print f(N->new(0, N->new(1, N->new(2, N->new(3))))), "\n";
```

```behavior
parses: yes
```

```output
1 2 3|1
```

## An arm that always goes round

Every path of the arm ends in next -- one through a nested next-if, one after an inner loop -- so it is a next, not a join.

```perl
sub f { my @c = @_; my @o; my $i = 0;
  while ($i <= $#c) { my $x = $c[$i];
    if ($x eq 'b') { if ($c[$i+1] eq 'w') { $i += 2; next } my $j = $i + 1; while ($j <= $#c) { $j++ } $i = $j; next }
    if ($x eq '.') { $i++; next }
    push @o, $x; $i++ }
  return "@o" }
print f(qw(a b w . c b x y)), "|", f(qw(a . b x)), "\n";
```

```behavior
parses: yes
```

```output
a c|a
```

## An element read before a call that may write it

A call may write any element it is passed; a read used after it is read at the top of the pass, or right after its own store.

```perl
sub emit { print "$_[0]\n" }
sub bump { $_[0] = uc $_[0] }
sub f { my @t = map { "L$_" } 0 .. 2;
  for my $i (0 .. $#t) { my $next = $i < $#t ? $t[$i+1] : 'undef'; emit($t[$i]); emit("br $next") }
  my @u = qw(a b); my $s = '';
  for my $i (0 .. $#u) { my $v = $u[$i]; bump($u[$i]); $s .= "$v$u[$i] " }
  return $s }
print f(), "\n";
```

```behavior
parses: yes
```

```output
L0
br L1
L1
br L2
L2
br undef
aA bB 
```

## A map over a range counts the range

The count of a dereferenced literal list is the list's length, not the comma operator's last element.

```perl
my @t = map { "L$_" } 0 .. 2; my @n = map { $_ * 2 } 5 .. 7; print "@t @n\n";
```

```behavior
parses: yes
```

```output
L0 L1 L2 10 12 14
```

## A plain sub declares its own self

Only a class body's $self is perl's; a plain sub's is a lexical, and a store's target is no read.

```perl
package C; sub new { bless {}, shift } sub g { "g$_[1]" }
sub f { my ($self, $to, @r) = @_; my $val = '';
  for my $i (0 .. $#r) { my $repr = $r[$i]; $val = $self->g($repr) if $repr ne $to }
  return $val }
package main; print C->new->f('Str', qw(Int Num Str)), "\n";
```

```behavior
parses: yes
```

```output
gNum
```

## A glob bind names its own package

*rr = \&A::rr under package B binds B::rr, which B's calls reach.

```perl
package A; sub rr { "rr$_[0]" }
package B; *rr = \&A::rr; sub f { return rr($_[0]) }
package main; *rr = \&A::rr; print B::f(3), rr(4), "\n";
```

```behavior
parses: yes
```

```output
rr3rr4
```

## A call into a package defined elsewhere

A package this program never defines is another module's, reached like an import.

```perl
eval 'package Other; sub g { "g$_[0]" } 1' or die;
sub f { return Other::g($_[0]) }
print f(2), "\n";
```

```behavior
parses: yes
```

```output
g2
```

## A defined-or defaulting to an allocation in a ternary arm

The allocation on the right of // moves control, so the arm is a real branch.

```perl
sub f { my ($r, $e) = @_; my $o = ""; for my $s ($e ? @{ $r->{s} // [] } : ()) { $o .= $s } return $o }
print f({s=>[1,2]}, 1), f({}, 1), f({s=>[3]}, 0), "\n";
```

```behavior
parses: yes
```

```output
12
```

## A reference to a ternary of variables

\($c ? $v : 0) refers to $v itself: the arms are spelled as locations.

```perl
package N { sub new { bless { v => $_[1] }, $_[0] } sub val { $_[0]{v} } }
sub f { my ($n) = @_; my $v = $n->val; return "v=${\(defined $v ? $v : q{u})}" }
sub g { my ($c) = @_; my $v = 7; my $r = \($c ? $v : 0); $$r = 9 if $c; my $s = 5; my $t = 6; my @r = \($c ? ($s, $t) : ()); ${$r[1]} = 0 if $c; return "$v $s $t" }
print f(N->new(5)), f(N->new(undef)), " ", g(1), " ", g(0), "\n";
```

```behavior
parses: yes
```

```output
v=5v=u 9 5 0 7 5 6
```

## A slice through a defaulted reference

A slice off a reference the program computed is a postfix slice of that expression.

```perl
sub f { my ($n) = @_; my $i = $n->{in} // []; my @r = grep { defined } @{[ @$i[1 .. $#$i] ]}; return "@r" }
print f({ in => [1, 2, 3] }), "|", f({}), "\n";
```

```behavior
parses: yes
```

```output
2 3|
```

## A defined-or die after a list assign

The die arm pushes nothing; the list assign's residue is not the fallback.

```perl
sub p { ("p$_[0]", length $_[0]) }
sub f { my ($a, $b) = @_; my ($ap, $al) = p($a); my ($bp, $bl) = p($b); ($a, $b) = ($ap, $bp); my $l = $al // die "no ($a)"; return "$a $b $l" }
print f("x", "yy"), "\n";
```

```behavior
parses: yes
```

```output
px pyy 1
```

## Arrays carried past a next in a loop

The value a next carries to the step is an array: its latch is an array variable, never a count.

```perl
sub f {
    my @body; my @params; my $name;
    for my $x (@_) {
        if (!ref $x) { next if $x eq 'sub'; $name = $x; }
        elsif (ref $x eq 'ARRAY') { if (@params) { @body = $x->@* } else { @params = $x->@* } }
    }
    return "$name|@params|@body";
}
print f("sub", "n", [1, 2], [3, 4, 5]), "\n";
```

```behavior
parses: yes
```

```output
n|1 2|3 4 5
```

## A push onto an array merged at a join

The mutator's container is the join variable itself, which is the aggregate.

```perl
sub f { my ($c, @n) = @_; my @l = (1); if ($c) { if ("@l" =~ /1/ && "@n" =~ /2/) { my @x; push @x, @n; @l = @x } } push @l, "}"; return "@l" }
print f(1, 2, 3), "|", f(0, 2), "\n";
```

```behavior
parses: yes
```

```output
2 3 }|1 }
```

## A sort over a dereferenced element before a read of a sibling key

A dereference handed to a call gives it the elements, never the slot that holds the reference.

```perl
sub f { my ($registry) = @_; my @lines;
    for my $cname (sort keys %$registry) { my $reg = $registry->{$cname}; my $fields = $reg->{fields} // [];
        my $is = $reg->{is_class} ? 1 : 0; my @sorted = sort { $a->{i} <=> $b->{i} } @$fields;
        push @lines, "$cname:" . join(",", map { $_->{i} } @sorted) if $is }
    return "@lines" }
print f({ A => { is_class => 1, fields => [{ i => 2 }, { i => 1 }] }, B => { fields => [] } }), "\n";
```

```behavior
parses: yes
```

```output
A:1,2
```

## An array rewritten in two ifs, then iterated

Each if merges two arrays into an array, and the copy is read where it stands.

```perl
sub f { my @lines; push @lines, "a", "b"; if ($_[0]) { my @n; for my $l (@lines) { push @n, uc $l } @lines = @n }
  if ($_[1]) { my @n; for my $l (@lines) { push @n, "$l$l" } @lines = @n } my $s = ""; for my $l (@lines) { $s .= $l } return $s }
print f(1, 0), f(0, 1), f(1, 1), f(0, 0), "\n";
```

```behavior
parses: yes
```

```output
ABaabbAABBab
```

## A demoted parameter stored into again

At the sub's top level the store is the parameter itself; an inner my in a loop still shadows it.

```perl
use v5.42; sub g ($x) { "g$x" } sub f ($c) { $c = g($c); return g($c) }
sub h ($x) { my $r = \$x; my @l; for (1..2) { my $x = $_; push @l, \$x } $$r = 0; join ",", $x, map { $$_ } @l }
print f(1), " ", h(5), "\n";
```

```behavior
parses: yes
```

```output
gg1 0,1,2
```

## A slice by a grep in an elsif arm

A named copy of the slice is declared after the grep's loop, not after the call it also reads.

```perl
sub mk { my ($op, @in) = @_; { op => $op, in => [@in] } } sub operation { $_[0]{op} } sub inputs { $_[0]{in} }
sub f { my ($c) = @_; my $op = operation($c); my @in = inputs($c)->@*; my @e;
  if ($op eq "A") { @e = @in } elsif ($op eq "H") { @e = @in[ grep { $_ % 2 } 0 .. $#in ] } else { return "u" } return "@e" }
print f(mk("A", 1, 2)), "|", f(mk("H", "k", 1, "j", 2)), "|", f(mk("X")), "\n";
```

```behavior
parses: yes
```

```output
1 2|1 2|u
```

## A last after a postfix if pays the loop's exit

The payment walk passes the diamond by its merge, as the edge test does.

```perl
sub f { my ($c) = @_; my ($name, $base); my $k = 0;
  while ($k++ < 5) { if (ref $c eq 'HASH') { $name = $c->{n}; my $a = $c->{a}; $base = $a->[0] if @$a > 0; last } $c = { n => "x", a => [] } }
  return ($name // 'u') . ($base // 'u') }
print f({ n => "e", a => ["b"] }), f(1), "\n";
```

```behavior
parses: yes
```

```output
ebxu
```

## Keys taken before a call writes through a reference

The keys are read where they stand, into a list, before the callee adds one.

```perl
sub add { my ($h) = @_; $h->{b} = 2; 2 }
sub f { my %pre = (a => 1); my $s = join(",", sort keys %pre); add(\%pre); return "$s|" . join(",", sort keys %pre) }
print f(), "\n";
```

```behavior
parses: yes
```

```output
a|a,b
```

## A slice through a scalar holding a reference

The scalar is spelled as itself and the slice is postfix: there is no array of that name.

```perl
sub f { my ($c, $i) = @_; return join "", grep { defined } @{$c}[$i + 1, $i + 2] } sub g { my ($h) = @_; return join ",", @{$h}{qw(a b)} }
print f([qw(a b c d)], 0), f([qw(a b)], 0), g({a => 1, b => 2}), "\n";
```

```behavior
parses: yes
```

```output
bcb1,2
```

## A local before a for modifier, read by a call after it

The modifier's loop restores only what it localised; the sub's local stands until the sub returns.

```perl
package C; sub new { bless { cache => {}, bind => undef }, shift }
sub inner { my ($self) = @_; join ",", sort keys(($self->{bind} // {})->%*) }
sub f { my ($self, @args) = @_;
  unless (@args) { my $r = $self->inner; $self->{cache}{n} = $r; return $r }
  local $self->{bind} = { ($self->{bind} // {})->%* };
  $self->{bind}{$_} = 1 for @args;
  my $r = $self->inner; $self->{cache}{n} = $r; return $r }
package main; my $o = C->new; print $o->f(), "|", $o->f(qw(a b)), "|", $o->inner, "\n";
```

```behavior
parses: yes
```

```output
|a,b|
```

## A labelled last out of a nested loop over a body array

A count nothing reads is not bound after the outer loop, where the body's array does not exist.

```perl
package N { sub new { my ($c, @in) = @_; bless { in => [@in] }, $c } sub inputs { $_[0]{in} } }
package C { sub new { bless { memo => {} }, shift }
sub f { my ($self, $node) = @_; my $r = 0; $self->{memo}{"$node"} = 0;
  INPUT: for my $input ($node->inputs()->@*) { my @flat = (ref($input) eq 'ARRAY') ? $input->@* : ($input);
    for my $el (@flat) { next unless defined $el && ref $el; if ($self->f($el)) { $r = 1; last INPUT } } }
  return $self->{memo}{"$node"} = $r || 1 } }
print C->new->f(N->new(1, [2, 3])), C->new->f(N->new(1, [2, N->new])), "\n";
```

```behavior
parses: yes
```

```output
11
```

## A list assign from a match

A match in list context yields its captures, or nothing when it fails; one target keeps its parens.

```perl
sub f { my ($n) = @_; my ($c, $s) = ($n // "") =~ /^(.*)::([^:]+)$/; return defined $c ? "$c $s" : "none" }
my ($w) = "abc" =~ /b/; my ($x) = "abc" =~ /z/;
print f("A::b"), "|", f("q"), "|", $w, defined $x ? "d" : "u", "\n";
```

```behavior
parses: yes
```

```output
A b|none|1u
```

## Values read after a delete, before a store

The list is read into a temporary where it stands, after the delete and before the store.

```perl
my %h = (a => 1, c => 3); delete $h{c}; my @v = sort values %h; $h{d} = 4; print "@v ", scalar(keys %h), "\n";
```

```behavior
parses: yes
```

```output
1 2
```

## A do block yields its last statement

An earlier statement's leftover is no part of the value; a map over a shared array reads each element as a hash.

```perl
my @F = ({name => "a"}, {name => "b"}); sub ff { return @F }
my %I = do { my $i = 0; map { $_->{name} => $i++ } @F }; sub ix { $I{$_[0]} }
print ix("a"), ix("b"), scalar(ff()), "\n";
```

```behavior
parses: yes
```

```output
012
```

## A length under use bytes

A do block holding `use bytes` counts octets; the pragma is part of the length, not of the block.

```perl
my $s = "\x{e9}"; utf8::upgrade($s);
print length($s), " ", do { use bytes; length($s) }, "\n";
```

```behavior
parses: yes
```

```output
1 2
```

## A count through an element before a push

A count of an array reached through a hash element is taken where it is read, not after a later push into the same array.

```perl
sub f { my ($self, $t) = @_; my $g = scalar @{ $self->{s} }; push $self->{s}->@*, $t; return "x$g" }
my $o = { s => [] }; print f($o, "a"), f($o, "b"), "\n";
```

```behavior
parses: yes
```

```output
x0x1
```

## A grep calling a method over an array a sort filled

The array holds the sorted list; a method call in the grep body does not make the sort result a reference.

```perl
use v5.42; use experimental "class";
class K { method isn($x) { $x =~ /a/ }
  method f(@g) { my @r = sort @g; my @n = grep { $self->isn($_) } @r; return "@n" } }
print K->new->f(qw(ba x aa)), "\n";
```

```behavior
parses: yes
```

```output
aa ba
```

## An element read through a reference before a call passed the reference

A sub handed the hash reference may store into it; the element read before the call keeps the value it read.

```perl
my %v = (a => {n => "x"}, b => {n => "y"}); sub vars { \%v } sub emit { my $h = $_[0]; $h->{n} = "z"; "e" }
sub f { my @l; for my $k (sort keys vars()->%*) { my $info = vars()->{$k}; my $s = $info->{n}; my $e = emit($info); push @l, "$s=$e" } "@l" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
x=e y=e
```

## An element read before a call, used in an arm after it

The read comes before the call though its only use is guarded by a test after the call.

```perl
my %v = (a => {n => "x"}, b => {n => "y"}); sub vars { \%v } sub emit { my $h = $_[0]; $h->{n} = "z"; $_[1] }
sub f { my @l; for my $k (sort keys vars()->%*) { my $info = vars()->{$k}; my $s = $info->{n}; my $e = emit($info, $k eq "a" ? 1 : undef); push @l, "$s=$e" if defined $e } "@l" }
print f(), "\n";
```

```behavior
parses: yes
```

```output
x=1
```

## An element of a named array read before a call handed a reference to it

The call writes the array through the reference; the element read before the call keeps the value it read.

```perl
sub w { $_[0][$_[1]] = "z"; 1 } sub f { my @a = qw(a b c); my $s = ""; my $i = 0; while ($i < 2) { my $v = $a[$i + 1]; if ($v ne "q") { w(\@a, $i + 1) } $s .= $v; $i++ } "$s @a" } print f(), "\n";
```

```behavior
parses: yes
```

```output
bc a z z
```

## A hash copied through a reference, then stored through it

The copy holds the values as they were; a store through the source reference after it is not seen.

```perl
sub f { my ($h) = @_; my %p = %$h; $h->{a} = 2; return "$p{a} $h->{a}" } print f({a=>1}), "\n";
```

```behavior
parses: yes
```

```output
1 2
```

## An array copied through a reference, then stored through it

The same for an array: the copy keeps the element the store replaced.

```perl
sub f { my ($h) = @_; my @p = @$h; $h->[0] = 2; return "$p[0] $h->[0]" } print f([1]), "\n";
```

```behavior
parses: yes
```

```output
1 2
```

## A copy read in a loop that stores through its source

The copy is taken once, before the loop; the loop stores through the source and keeps reading the copy.

```perl
sub f { my ($h) = @_; my %p = %$h; for my $k (sort keys %p) { my $v = $p{$k}; $h->{$k} = $v + 10; print "$v $p{$k};" } return "" } print f({a=>1, b=>2}), "\n";
```

```behavior
parses: yes
```

```output
1 1;2 2;
```
