# ABOUTME: A store through an undef `my` scalar (`$$p = 3`) makes the scalar (autovivification),
# ABOUTME: as perl does, and a later `$$p` reads it (2026-11-19 probe im23).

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

round_trips(q{my $p; $$p = 3; print "$$p\n";}, 'a store, then a read');
round_trips(q{my $x; my @l = (1,2); $x->[0] = 5; my ($p, $q); $$p = 3; print "$x->[0] $$p\n";}, 'im23');
round_trips(q{my $p; $$p = 3; print ref($p), "\n";}, 'the scalar holds a SCALAR reference');

done_testing;
