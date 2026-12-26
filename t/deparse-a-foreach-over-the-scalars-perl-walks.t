# ABOUTME: a foreach whose callee may keep a reference to the iterator, delete from the hash sliced, move the list, or store
# ABOUTME: the topic: it walks the scalars perl pushed, and `$_` read after a call is the global the pass aliased.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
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
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    unlike $err, qr{GAP:}, "$name: built";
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

round_trips(<<'EOP', q{a hash slice, a callee that deletes});
use v5.42; my %h = (a => 1, b => 2); my %o = (x => 1); sub drop ($k) { delete $o{$k}; return } for my $v (@h{ sort keys %h }) { drop("x"); $v .= "!"; } print join(",", map { "$_$h{$_}" } sort keys %h), scalar(keys %o), "\n";
EOP

round_trips(<<'EOP', q{constants, whose references are kept});
use v5.42; sub k { \$_[0] } my @r; for my $i (0, 1) { my $x = k($i); push @r, $x } print join(",", map { $$_ } @r), "\n";
EOP

round_trips(<<'EOP', q{variables, whose references are kept});
use v5.42; sub k { \$_[0] } my ($p, $q) = (3, 4); my @r; for my $i ($p, $q, 5 + $p) { my $x = k($i); push @r, $x } $p = 7; ${ $r[1] } = 9; print join(",", map { $$_ } @r), " $p $q\n";
EOP

round_trips(<<'EOP', q{constants handed to a call whose value is kept});
use v5.42; sub way ($o, $c, $i) { return $i ? $o : $c } sub f ($o, $c, $yes, $no) { my @v; for my $i (0, 1) { my $m = way($o, $c, $i); push @v, $i ? "$no$m" : "$yes$m" } return "@v" } print f("o", "c", "y", "n"), "\n";
EOP

round_trips(<<'EOP', q{constants handed to a code value});
use v5.42; sub f ($o, $t) { my %v; for my $i (0, 1) { next if $t && $i; my $m = $o->($i, "x"); $v{$i} = $m; } return join ",", map { "$_$v{$_}" } sort keys %v } print f(sub ($i, $s) { "$s$i" }, 0), " ", f(sub ($i, $s) { "$s$i" }, 1), "\n";
EOP

round_trips(<<'EOP', q{qw(...) beside a map});
use v5.42; sub g ($i) { my %h = (a1 => 1, k0 => 2, k1 => 3, b => 4); for ( qw(a1 b), map {"k$_"} 0 .. $i ) { delete $h{$_} } return join ",", sort keys %h } print g(0), " ", g(1), "\n";
EOP

round_trips(<<'EOP', q{the topic after a method call});
use v5.42; package E { sub new { bless [], shift } sub emit ($s, %o) { push @$s, 1; join "", $o{in}->@* } } sub f ($b, @v) { my @p; push @p, "<$_>" for @v; my $l = @p ? shift @p : ""; $l = $b->emit(in => [ $l, $_ ]) for @p; return $l } print f(E->new, 1, 2, 3), "\n";
EOP

round_trips(<<'EOP', q{the topic called, after its argument's call});
use v5.42; package E { sub new { bless [], shift } sub emit ($s, %o) { join "", $o{in}->@* } } my @g; sub f ($b, $t) { my %p = (a => [ sub ($x) { push @g, $x }, sub ($x) { push @g, "!$x" } ]); if (my $st = $p{$t}) { my $n = 0; $_->( $b->emit(in => [ "v", $n++ ]) ) for $st->@*; return $n } 0 } print f(E->new, "a"), " @g\n";
EOP

round_trips(<<'EOP', q{a list its body grows});
use v5.42; my $r; $r = [ sub { push @$r, sub { print "late\n" } if @$r < 3 }, sub { print "two\n" } ]; sub f ($st) { $_->() for $st->@* } f($r);
EOP

round_trips(<<'EOP', q{a callee storing the topic});
use v5.42; our @w = (1, 2); my $c = sub { $_ .= "x" }; sub f ($r, $k) { $k->() for $r->@*; return "@$r" } print f(\@w, $c), "\n";
EOP

round_trips(<<'EOP', q{the topic after a call that shifts the list});
use v5.42; no strict; no warnings; @main::w = ("a", "b", "c"); my $c = sub { shift @main::w if @w == 3; "" }; sub f ($r, $k) { my $o = ""; for ($r->@*) { $o .= $k->(); $o .= $_ } return $o } print f(\@main::w, $c), "\n";
EOP

round_trips(<<'EOP', q{the topic after a call that stores the next element});
use v5.42; no strict; no warnings; @main::w = ("a", "b", "c"); my $c = sub { $main::w[1] = "z"; "" }; sub f ($r, $k) { my $o = ""; for ($r->@*) { $o .= $_; $o .= $k->(); $o .= $_ } return $o } print f(\@main::w, $c), "\n";
EOP

round_trips(<<'EOP', q{the topic either side of a call that stores it});
use v5.42; no strict; no warnings; @main::w = ("a", "b", "c"); my $c = sub { $_ .= "x"; "" }; sub f ($r, $k) { my $o = ""; for ($r->@*) { $o .= $_; $o .= $k->(); $o .= $_ } return $o } print f(\@main::w, $c), "@main::w\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; no strict; no warnings; @main::w = ("a", "b", "c"); my $c = sub { push @main::w, "q" if @main::w < 5; unshift @main::w, "u" if @w == 5; "" }; sub f ($r, $k) { my $o = ""; for ($r->@*) { $o .= $k->(); $o .= /b/ ? "B" : $_; last if length $o > 9 } return $o } print f(\@main::w, $c), "@main::w\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a match on the topic after a call: built};

round_trips(<<'EOP', q{the same over an array});
use v5.42; my $c = sub { $_ .= "x"; "" }; sub f ($k, @r) { my $o = ""; for (@r) { $o .= $_; $o .= $k->(); $o .= $_ } return "$o@r" } print f($c, "a", "b"), "\n";
EOP

round_trips(<<'EOP', q{the topic called twice});
use v5.42; sub f ($r) { my $n = 0; for ($r->@*) { $n += $_->(1); $n += $_->(2) if ref $_; } $n } print f([ sub ($x) { $x }, sub ($x) { $x * 10 } ]), "\n";
EOP

round_trips(<<'EOP', q{a split's values, substituted into and matched});
use v5.42; package E { sub new { bless [], shift } sub emit ($s, $x) { push @$s, $x; "[$x]" } } sub f ($b, $t) { my @o; for my $l (split /(?<=\n)/, $t) { my $nl = $l =~ s/\n\z// ? "\n" : ""; my @p; pos($l) = 0; while (pos($l) < length $l) { if ($l =~ /\G([a-z]+)/gc) { push @p, $b->emit($1); next } $l =~ /\G(.)/gc; push @p, "<$1>" } push @o, shift(@p) . "@p", $nl } join "", @o } print f(E->new, "ab1c\n2d\nx"), "\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; package G { sub new ($c, @n) { bless [@n], $c } sub component ($s) { return @$s } } package N { sub new ($c, $i) { bless { i => $i }, $c } sub index ($s) { $s->{i} } } sub f ($g) { my %m; $m{ "k" . $_->index } = $_->index + 1 for grep { $_->index > 1 } $g->component; my $all = 0; $all < $_->index + 1 and $all = $_->index + 1 for grep { $_->index } $g->component; join(",", map { "$_$m{$_}" } sort keys %m) . " $all" } print f(G->new(map { N->new($_) } 0 .. 3)), "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a grep of what a method returns, a method in the body: built};

round_trips(<<'EOP', q{a grep of what a sub returns, stored through});
use v5.42; my @a = (1, 2, 3); sub all { return @a } my $k = sub { $_ .= "x"; 1 }; $k->() for grep { $_ > 1 } all(); print "@a\n"; $_ *= 10 for grep { $_ > 1 } all(); print "@a\n"; $k->() for grep { $_ > 1 } @a; print "@a\n";
EOP

round_trips(<<'EOP', q{a split's values, stored through by a callee});
use v5.42; my $k = sub { $_[0] .= "y" }; my $o = ""; for my $x (split /,/, "a,b") { $x .= "z"; $k->($x); $o .= $x } print "$o\n";
EOP

done_testing;
