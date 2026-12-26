# ABOUTME: A vivifying Slice (a slice a foreach, map or grep aliases: each element it names made to exist)
# ABOUTME: renders so the emitted program grows the array or hash as perl does -- never a read-only slice.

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

# not_wrong($src, $name): perl's answer, or a refusal by name -- never another answer.
sub not_wrong ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return pass "$name: refused";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    return pass "$name: refused by name" if !defined $out && ( $d->gap // '' ) =~ /\AGAP: |\Ano main::__PROGRAM__ in the graph/;    # (skipped by name: B::SoN says why)
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}




round_trips('use v5.36; my @f = (1, 2); my $n = 5; my @g = grep { defined } @f[0 .. $n - 1]; print scalar(@f), " ", scalar(@g), "\n";',
    'a grep over an array slice of run-time indices grows the array');
round_trips('use v5.36; my @f = (1, 2); my $n = 5; my $c = 0; for (@f[0 .. $n - 1]) { $c++ } print scalar(@f), " $c\n";',
    'a foreach over one grows it too');
round_trips('use v5.36; my %h; my @k = grep { 1 } qw(a b); my @x = map { 1 } @h{@k}; print join(",", sort keys %h), "\n";',
    'a map over a hash slice of run-time keys makes the keys');
done_testing;
