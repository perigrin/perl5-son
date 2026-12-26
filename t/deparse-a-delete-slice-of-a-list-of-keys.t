# ABOUTME: A Delete of kind hash_slice (`delete @h{LIST}` in void context, its keys a run-time list)
# ABOUTME: renders as each key deleted in order: perl's answer, never one key deleted.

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




round_trips( 'use v5.36; my %h = (a => 1, b => 2, c => 3); my @k = grep { $_ ne "b" } sort keys %h; delete @h{@k}; print join(",", sort keys %h), "\n";', 'an array of keys' );
round_trips( 'use v5.36; my $d = { m => { a => 1, b => 2 } }; my @g = grep { $_ eq "a" } keys $d->{m}->%*; delete $d->{m}->@{@g}; print join(",", sort keys $d->{m}->%*), "\n";', 'through a reference' );
round_trips( 'use v5.36; my %h = (a => 1); my @k = grep { 0 } keys %h; delete @h{@k}; print scalar(keys %h), "\n";', 'no keys' );
done_testing;
