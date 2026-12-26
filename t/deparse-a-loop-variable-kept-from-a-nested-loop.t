# ABOUTME: a variable undef before the loops and given the outer one's iterator inside a nested one: the header does not take
# ABOUTME: the iterator for a typed value where a call may keep its alias.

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

round_trips(<<'EOP', q{an iterator handed to a sub that keeps it});
use v5.42; my @k; sub keep { push @k, \$_[0]; 1 } sub f (@l) { my $w; for my $n (@l) { next unless ref $n; if ($n->[0] == 1) { keep($n); next } for my $s (1, 2) { $w = $n if $s == $n->[0] } } return $w ? "@$w" : "u" } print f([1], [2, 5]), "|", f([1]), "|", f(), "|", scalar(@k), "\n";
EOP

round_trips(<<'EOP', q{a reference to it kept});
use v5.42; my %k; sub f (@l) { my $w; for my $n (@l) { if ($n > 1) { $k{$n} = \$n; next } $w = $n } return $w // "u" } print f(2, 1, 3), f(3), f(), " ", join(",", map { "$_${$k{$_}}" } sort keys %k), "\n";
EOP

round_trips(<<'EOP', q{three loops down, over what a method returns});
use v5.42; package G { sub new { bless { l => $_[1] }, $_[0] } sub all ($s) { $s->{l}->@* } } sub f ($g) { my (%p, @s, $w); for my $n ($g->all) { next unless ref $n; my $t = $n->[0]; if ($t eq "p") { $p{ $n->[1] } = $n; next } if ($t eq "s") { push @s, $n } elsif ($t eq "a") { for my $x ($n->[1]->@*) { my @q = ($x); while (defined(my $v = shift @q)) { for my $u (1 .. $v) { if ($u == 3) { $w = $n; next } die "GAP" if $u == 9; push @q, 1 if $u == 5 } } } } } return join ",", scalar(@s), sort(keys %p), $w ? $w->[0] : "u" } print f(G->new([["p", 1], ["s"], ["a", [1, 3, 5]], 7])), "|", f(G->new([["p", 2]])), "\n";
EOP

done_testing;
