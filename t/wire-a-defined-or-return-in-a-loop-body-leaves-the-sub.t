# ABOUTME: `$c = E // return X while C` -- a `//` in a loop body whose fallback leaves the sub --
# ABOUTME: is a guarded exit there, as it is outside a loop: If(Not(Defined(E))), the body going on with E.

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

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) { my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s; fail "$name: renders"; diag $g; return }
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}



# FOUND SELF-HOSTING (chalk's WireCheck::_shared_aggregate_read_before_a_call: a closure's
# `$c = $g->{by}{ ... } // return 0 while $c->{op} eq 'Coerce'`).
round_trips(q{sub f { my ($g, $id) = @_; my $c = $g->{$id} // return 0; $c = $g->{$c->{to}} // return 9 while $c->{op} eq 'Coerce'; return $c->{v} } my $g = { a => { op => 'Coerce', to => 'b' }, b => { op => 'Coerce', to => 'c' }, c => { op => 'x', v => 7 }, d => { op => 'Coerce', to => 'z' } }; print f($g, 'a'), f($g, 'd'), f($g, 'q'), "\n";}, 'a while modifier');
round_trips(q{sub f { my @l = @_; my $s = 0; for my $x (@l) { my $v = $x // return "u$s"; $s += $v } return $s } print f(1, 2), f(1, undef, 3), "\n";}, 'a foreach body');
# (a `//` with a value fallback in a map, the sub's last statement: no exit --
# its fallback reaches the sub's end only past the join)
round_trips(q{sub h { my $s = shift; join ",", map { "$_=" . ($s->{$_} // "u") } sort keys %$s } print h({ a => 1, b => undef }), "\n";}, 'a value fallback in a map ending a sub');

done_testing;
