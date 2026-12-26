# ABOUTME: A ternary whose arm stores an element yields what the arm yields, read where the arm reads it;
# ABOUTME: an arm that localizes an element, or a ternary taken as an lvalue, still refuses.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::Wire ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { SoN::Wire::by_name(Sereal::Decoder->new->decode($j)) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    is $err, '', "$name: the producer says nothing";
    if (!$data) { fail "$name: translates"; return }
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) {
        my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s;
        fail "$name: renders"; diag $g; return;
    }
    my $got = run_perl($out);
    is $got, $want, $name
        or diag "--- emitted ---\n$out--- got ---\n$got--- want ---\n$want";
}

# Only the output: under a todo, the stderr check would pass and count as
# an unexpected success.
sub output_matches ($src, $name) {
    my $out = SoN::Deparse->new->render(graph_of($src) // {}) // return fail "$name: renders";
    is run_perl($out), run_perl($src), $name;
}

sub refuses ($src, $cause, $name) {
    graph_of($src);
    like producer_stderr(), $cause, "$name: refused, naming its cause";
}


# A constant stored value merges, in scalar, list and the caller's context.
# WANT 0 is the caller's context: taken for void, the value was dropped and
# the sub returned its last array (07|08) or nothing (`return ();`).
round_trips(q{my @a = (0); my $c = 1; my $x = $c ? ($a[0] = 7) : ($a[0] = 8); print "$x $a[0]\n";},
    'scalar context, both arms store');
round_trips(q{sub f { my @a = (0); $_[0] ? ($a[1] = 7) : ($a[1] = 8) } print f(1), "|", f(0), "\n";},
    'the last statement of a sub');
round_trips(q{sub f { my @a = (0); return $_[0] ? ($a[0] = 7) : 8 } print f(1), f(0), "\n";},
    'under return');
round_trips(q{my @a=(0); sub f { return $_[0] ? ($a[0]=7) : ($a[1]=8) } print f(1), f(0), " @a\n";},
    'under return, an outer array');
round_trips(q{my @a = (0); sub f { $_[0] ? ($a[0] = 7) : ($a[0] = 8) } for my $c (1,0) { my @l = f($c); print "@l @a\n" }},
    'the last statement, called in list context');
round_trips(q{my %h; for my $c (1,0) { my $x = $c ? ($h{k} = "s") : "n"; print "$x\n" }},
    'a hash element in a loop');
round_trips(q{my %h; for my $c (1,0) { my @r = ($c ? ($h{k} = "s") : "n"); print "@r\n" }},
    'list context');
round_trips(q{my @a = (0); for my $c (1,0) { print $c ? ($a[0] = 7) : 8, " @a\n" }},
    'a print argument');
round_trips(q{my @a = (0); for my $c (1,0) { for my $d (1,0) { my $x = $c ? ($d ? ($a[0] = 1) : 2) : 3; print "$x @a;" } } print "\n";},
    'a nested ternary: the outer arm yields the inner merge');
round_trips(q{my @a = (0,0); for my $c (1,0) { my $x = $c ? ($a[0] = $a[1] = 5) : 8; print "$x @a\n" }},
    'a chained store');
round_trips(q{my %h; my $k = 0; for my $c (1,0) { my $x = $c ? ($h{$k++} = 5) : 8; print "$x $k ", join(",", map {"$_=$h{$_}"} sort keys %h), "\n" }},
    'a key with an effect');
round_trips(q{my $r = [0]; for my $c (1,0) { my $x = $c ? ($r->[0] = 7) : 8; print "$x @$r\n" }},
    'an arrayref element');
round_trips(q{our @A = (0); for my $c (1,0) { my $x = $c ? ($A[0] = 7) : 8; print "$x @A\n" }},
    'a package array element');
round_trips(q{my @a = (0); for my $c (1,0) { my $x = $c ? ($a[0] = 7) : ($a[0] = 8); $a[0]++; print "$x @a\n" }},
    'the value is a copy, not the element');
round_trips(q{my @a; my $k="ab"; for my $c (1,0) { my $x = $c ? ($a[0] = 1) : chop $k; print "$x $k @a\n" }},
    'a chop in the other arm');

# SAME at base, and must stay so.
round_trips(q{my @a=(0); my $n=0; sub f { $_[0] ? ($a[0]=7) : ($n=8) } print f(1), f(0), " $n @a\n"},
    'an element store beside a scalar store, last statement');
round_trips(q{my @a=(0); sub f { $_[0] ? ($a[0]=7) : ($a[1]=8) } my $s = f(1); my @l = f(0); print "$s @l @a\n"},
    'two element stores, last statement, scalar and list callers');
round_trips(q{my @a = (5); sub f { $_[0] ? ($a[0] = 7) : ($a[0] = $a[0] + 1) } print f(1), f(0), " @a\n"},
    'a stored expression as the last statement is its value');
round_trips(q{my %h; sub f { $_[0] ? ($h{$_[1]} = $_[2]) : ($h{z} = 0) } print f(1, "a", 4), f(0), " ", join(",", map {"$_=$h{$_}"} sort keys %h), "\n"},
    'a stored argument as the last statement');
round_trips(q{my @a=(0); sub f { $_[0] ? ($a[0]=7) : die "x\n" } print f(1), " @a\n";},
    'an element store beside a die, last statement');
round_trips(q{my @a=(0); for my $c (1,0) { my $x = $c ? push(@a,3) : 0; print "$x @a\n" }},
    'a push in an arm');
round_trips(q{my @a = (0); for my $c (1,0) { $c ? ($a[0] = 7) : ($a[0] = 8); print "@a\n" }},
    'the void form');

# (its value, the element read before the store, is pinned where it stands:
# made there -- Chalk::Regex::Graph::emit_prog, `$empty ? $state{nslots}++ : undef`)
round_trips(q{my @a=(1,2); for my $c (1,0) { my $x = $c ? $a[0]++ : 5; print "$x @a\n" }},
    'a postincrement');
round_trips(q{my @a = (0, 3); for my $c (1,0) { my $x = $c ? ($a[0] += 2) : 8; print "$x @a\n" }},
    'an op-assign');
round_trips(q{my @a=(5); for my $c (1,0) { my $x = $c ? ($a[0] = $a[0] + 1) : ($a[0] = $a[0] * 10); print "$x @a\n" }},
    'a stored value reading the element');
round_trips(q{my @a=(1); my $r=\$a[0]; for my $c (1,0) { my $x = $c ? ($a[0] = $$r + 1) : 8; print "$x @a\n" }},
    'a stored value reading the element through a reference');
round_trips(q{my @a=(1,2); for my $c (1,0) { for my $e (@a) { my $x = $c ? ($a[0] = $e + 1) : 8; print "$x @a;" } print "\n" }},
    'a stored value reading a foreach alias of the element');
round_trips(q{my %h; my $k="ab"; for my $c (1,0) { my $x = $c ? ($h{chop $k} = $k) : 8; print "$x $k ", join(",", map {"$_=$h{$_}"} sort keys %h), "\n" }},
    'a chop in the key');
round_trips(q{my %h; my $k="ab\n"; for my $c (1,0) { my $x = $c ? ($h{chomp $k} = $k) : 8; print "[$x] [$k] ", join(",", map {"$_=$h{$_}"} sort keys %h), "\n" }},
    'a chomp in the key');
# (THE STORED `$k` IS READ AFTER THE KEY'S undef, as perl reads it by alias,
# since 2026-11-21: the stored value is then the constant undef, and merges.)
round_trips(q{my %h; my $k="ab"; for my $c (1,0) { my $x = $c ? ($h{undef $k} = $k) : 8; print defined $x ? $x : "u", " ", join(",", map {"$_=".($h{$_}//"u")} sort keys %h), "\n" }},
    'an undef in the key');
round_trips(q{my @a; my $k="ab"; for my $c (1,0) { my $x = $c ? ($a[chop $k] = $k) : 8; print "$x $k\n" }},
    'a chop in the index');
round_trips(q{my %h; my $k="ab"; for my $c (1,0) { my $x = $c ? ($h{$k =~ tr/a/z/} = $k) : 8; print "$x $k ", join(",", map {"$_=$h{$_}"} sort keys %h), "\n" }},
    'a tr/// in the key');
# (a call, the arm's last effect, yields its own value, made where it ran --
# see "an arm whose value is a call" below)
round_trips(q{sub inc { $_[0]++ } my @a=(0); for my $c (1,0) { my $x = $c ? inc($a[0]) : 5; print "$x @a\n" }},
    'a writing call of a lexical array element');

# The merged value re-reads the element after the store, through the same
# key. A key that reads memory -- an element, a size, keys -- reads it after
# the store too, and names another element; a key with an effect (chop,
# above) runs it again.
round_trips(q{my @a = (0,5); for my $c (1,0) { my $x = $c ? ($a[$a[0]] = 1) : 8; print "$x @a\n" }},
    'an index that reads the array');
round_trips(q{my $r = [0,5]; for my $c (1,0) { my $x = $c ? ($r->[$r->[0]] = 1) : 8; print "$x @$r\n" }},
    'an arrayref index that reads the array');
round_trips(q{my @a = (0,5); my $c = shift // 1; my $x = $c ? ($a[$a[0]] = 1) : 8; print "$x @a\n"},
    'an index that reads the array, outside a loop');
round_trips(q{my %h = (k=>'k', x=>0); for my $c (1,0) { my $x = $c ? ($h{$h{k}} = 'z') : 8; print "$x $h{k}\n" }},
    'a key that reads the hash');
round_trips(q{my @a = (0,5); for my $c (1,0) { my $x = $c ? ($a[scalar(@a)] = 1) : 8; print "$x @a\n" }},
    'an index that reads the size');
round_trips(q{my %h = (a=>1); for my $c (1,0) { my $x = $c ? ($h{scalar(keys %h)} = 1) : 8; print "$x\n" }},
    'a key that counts the keys');
round_trips(q{my @a = (0,5); my @b = (1); for my $c (1,0) { my $x = $c ? ($a[$b[0]] = 1) : 8; print "$x @a\n" }},
    'an index that reads another array');
# WANT 0 pushes nothing, as for a stored value that is not a constant: an
# if/else ending a sub (chalk's StructPromotion::_check_subscript_access,
# keyed on `$i->value()`) still yields its value and translates, as at base.
round_trips(q{my %h = (k=>'a'); sub f { if ($_[0]) { $h{$h{k}} = 7 } else { $h{z} = 8 } } print f(1), f(0), "\n";},
    'an if/else ending a sub, a key that reads the hash');
round_trips(q{package O { sub new { bless {v=>$_[1]}, $_[0] } sub value { $_[0]{v} } } my %s; sub f { my $i = shift; if ($i) { $s{k}{$i->value()} = 1 } else { $s{n} = 1 } } f(O->new("x")); f(0); print join(",", sort keys %s), " ", join(",", keys %{$s{k}}), "\n";},
    'an if/else ending a sub, a method call in the key');
# A READ THROUGH AN AUTOVIVIFYING ELEMENT (`$u->[0]{k}`: `$u->[0]` is an
# lvalue) stores nothing after it: it reads the arm's last memory, so the
# merge reads the same.
# A READ THROUGH AN ELEMENT VIVIFIES IT (audit 2026-11-22, W9): the arm now
# stores $u->[0], as perl does, and that store in a consumed arm is refused.
# (Refused once: chalk printed u0 for perl's u1. The read is the arm's last
# memory version, made where it stands, and chalk now vivifies: merged --
# chalk's llvm-a-ternary-arm-whose-value-is-a-call.t checks the answer.)
round_trips(q{sub g { my ($u, $c) = @_; my $l = $c ? $u->[0]{ll} : 5; print defined $l ? "d" : "u", scalar(@$u), "\n" } g([], $_) for 1, 0;},
    'an arm that reads through an autovivifying element');
round_trips(q{sub f { ([], $_[0]) } my ($u, $e) = f(0); my $l = !$e && $u->[0]{ok} ? $u->[0]{ll} : undef; print defined $l ? "d" : "u", scalar(@$u), "\n";},
    'the same read after an autovivifying condition');
round_trips(q{my @a = (0,5); my $i = 1; for my $c (1,0) { my $x = $c ? ($a[$i] = 1) : 8; print "$x @a\n" }},
    'a lexical scalar index');
round_trips(q{my @a = (0,0); my $i = 0; for my $c (1,0) { my $x = $c ? ($a[$i+1] = 1) : 8; print "$x @a\n" }},
    'an arithmetic index over a lexical scalar');

# A `local` in an arm with no block of its own lasts past the arm.
refuses(q{my @a=(0); for my $c (1,0) { my $x = $c ? (local $a[0] = 7) : 8; print "$x $a[0]\n" }},
    qr/GAP: a `local` under a condition/,
    'a local element');

# An lvalue ternary yields the element itself; a merged value is a copy.
my $lvalue = qr/GAP: a ternary whose arm stores an element is an lvalue/;
round_trips(q{sub set { $_[0] = "w" } my @a=(0); my $z=8; for my $c (1,0) { set($c ? ($a[0]=7) : $z); print "@a $z\n" }},
    'a call argument: the sub writes the arm\'s scalar');
round_trips(q{sub set { $_[0] = "w" } my @a=(0); my ($y, $z) = (3, 8); for my $c (1,0) { for my $d (1, 0) { set($c ? ($a[0]=7) : $d ? $y : $z); print "@a $y $z\n" } }},
    'a call argument, a choice in an arm');
refuses(q{my @a=(0); my $z=8; for my $c (1,0) { my $r = \($c ? ($a[0]=7) : $z); $$r = 9; print "@a $z\n" }},
    $lvalue, 'a reference to the ternary');
round_trips(q{sub set { $_[0] = "w" } my @a=(1,2); for my $c (1,0) { set($c ? $a[0] : $a[1]) } print "@a\n"},
    'a ternary of lexical array elements passed to a writing call');

# Refused as before.
refuses(q{my @a=(0); for my $c (1,0) { my $x = eval { $c ? ($a[0]=7) : die "no\n" }; print defined $x ? $x : "u", " $a[0]\n" }},
    qr/GAP: value-context ternary with a branch-guarded element store not yet lowered/,
    'a die arm inside eval');
round_trips(q{my @a = (0); for my $c (1,0) { my @r = ($c ? (($a[0]=1), 2) : 3); print "@r @a\n" }},
    'a multi-element list arm');

# A short-circuit whose arm stores an element is a guarded effect branch.
output_matches(q{my %h; for my $c (1,0) { my $x = $c && ($h{k} = 9); print "$x\n" }}, '&& with an element store');

# A REFERENCE TO AN ELEMENT stands where it is taken, and makes the element.
output_matches(q{my %h; for my $c (1,0) { $c ? \$h{a} : 0; print exists $h{a} ? "e" : "n", "\n" }}, 'a void refgen arm');

# DIFF at base too, by causes outside this ternary.
todo 'DIFF at base: map does not vivify an aliased element' => sub {
    output_matches(q{my %h; my @r = map { $_ } $h{a}; print exists $h{a} ? "e" : "n", "\n"}, 'map over an element');
};
# A callee write into an element, read back in the loop that makes it:
# a read in a loop of a slot the sub mutates is not the flatten shortcut.
output_matches(q{sub set { $_[0] = "w" } my @a=(0,0); for my $c (1,0) { $c && set($a[$c]); print "@a\n" }}, 'set($a[$c]) under &&');
todo 'DIFF at base: a returned stored expression pushes nothing (renders return ())' => sub {
    output_matches(q{my @a = (5); sub f { return $_[0] ? ($a[0] = $_[1]) : 8 } print f(1, 3), f(0), " @a\n"}, 'return of a stored argument');
};
todo 'DIFF at base: a ternary ending a sub, whose key reads memory, pushes nothing' => sub {
    output_matches(q{my %h = (k=>'a'); sub f { $_[0] ? ($h{$h{k}} = 7) : 8 } my @r = (f(1), f(0)); print "@r\n"}, 'a WANT 0 ternary, a key that reads the hash');
};
# AN IF/ELSE THAT ENDS A SUB yields its arms' values to the caller. An arm
# that stores an element and THEN yields a constant merged nothing: the
# value was not the store's, so the re-read could not stand for it, and
# the Return took a stale stack slot -- the sub's last argument, `XY` for
# perl's `12`. chalk's Earley::_scan ends so. A constant a later statement
# yields reads nothing, and merges as itself.
round_trips(q{use v5.42; no warnings; my %h; sub g ($k, $x) { if ($k) { 1 } else { $h{$k} = 3; 2 } } print g(1, "X"), g(0, "Y"), "\n";},
    'an if/else ending a sub, an arm storing then yielding a constant');
round_trips(q{use v5.42; no warnings; sub g ($k) { my %h; if ($k) { $h{a} = 3; 1 } else { 2 } } print g(1), g(0), "\n";},
    '... the store in the true arm');
round_trips(q{use v5.42; no warnings; my %c; sub g ($k, $v, $e, $p, $ag) { if (exists $c{$k}) { $c{$k} .= $v; if ($e == $p && $ag) { push $ag->@*, 1 } } else { $c{$k} = $v; if ($e == $p && $ag) { push $ag->@*, 2 } } } my @ag; print join("|", map { $_ // "u" } scalar(g("a", "x", 1, 1, \@ag)), scalar(g("a", "y", 1, 2, \@ag)), scalar(g("c", "w", 2, 2, \@ag))), "\n";},
    '... each arm ending in an if of its own');
# SO IS A PARAMETER: it reads no memory.
round_trips(q{use v5.42; no warnings; my %h; sub g ($k, $x) { if ($k) { 1 } else { $h{$k} = 3; $x } } print g(1, "X"), g(0, "Y"), "\n";},
    'an if/else ending a sub, an arm storing then yielding a parameter');
# AN ELSIF ARM yields its nested if's merge, which the sub's last statement
# spells whole: no refusal. chalk's Desugar::_create_helpers and
# EagerPinning::_expand_elsif_chain end so.
round_trips(q{package R { sub new { shift; bless {@_}, "R" } } sub ch { my ($h, $q, $b) = @_; if ($q eq '+') { my $n = "${b}p"; $h->{$n} = R->new(name => $n) } elsif ($q eq '*') { my $n = "${b}s"; $h->{$n} = R->new(name => $n) } } my %h; ch(\%h, '+', 'x'); ch(\%h, '*', 'y'); ch(\%h, '?', 'z'); print join(",", sort keys %h), "\n";},
    'an if/elsif ending a sub, each arm storing a constructed object');
# ONE THAT READS MEMORY refuses, rather than return a stale slot: spelled as
# the sub's last statement, the arm ended at its store and the read was lost.
round_trips(q{use v5.42; no warnings; my %h = (z => 5); sub g ($k) { if ($k) { 1 } else { $h{$k} = 3; $h{z} } } print g(1), g(0), "\n";},
    'an if/else ending a sub, an arm storing then yielding an element');

todo 'DIFF at base: a glob alias of an element is not seen' => sub {
    output_matches(q{our $G; my @a=(1); *G = \$a[0]; $a[0] = $G + 1; print "@a\n"}, 'a glob alias');
};

# AN ARM WHOSE VALUE IS A CALL, ITS LAST EFFECT (Chalk::Regex::Graph::if_:
# `$x = $t == $e ? $t : $self->node(..., stamp => $state{stamp}{$v})`, the
# argument vivifying $state{stamp}): the value is made where the call runs,
# after the arm's store, and nothing runs between it and the join.
round_trips(q{my %h; my $n = 0; sub f { ++$n . ":" . ( $_[0] // 'u' ) } for my $v (qw(a b)) { $h{$v} = $v eq 'a' ? 7 : f( $h{s}{$v} ) } print "$h{a} $h{b} ", ref $h{s}, "\n";},
    'an arm whose value is a call that vivifies its argument');
# (and a read pinned where it stands, the arm's last memory version:
# Chalk::Regex::Graph::build's `$p->{tree}{items}[0]`, vivifying {items})
graph_of(q{sub g { my ($p) = @_; my $f = $p->{tree}{t} eq 'seq' ? $p->{tree}{items}[0] : $p->{tree}; $f } my $x = { tree => { t => 'seq' } }; my $r = g($x); my $t = $x->{tree}; my $k = ref $t->{items}; my $y = g({ tree => { t => 'x' } }); print defined $r ? "d" : "u", " $k $y->{t}\n";});
is producer_stderr(), "", "an arm whose value is a pinned read after a vivify: the producer says nothing";
# (its answer is chalk's test: llvm-a-ternary-arm-whose-value-is-a-call.t -- the deparser
# hoists a later read of the vivified element above its own `my`, ternary or not)

done_testing;
