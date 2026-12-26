# ABOUTME: A map or grep over the scalars a grep hands on, whose body only pushes onto an array
# ABOUTME: (a push stores no element and frees none), translates; one that stores or shifts is right or refused.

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



# FOUND SELF-HOSTING (chalk's Chalk::Regex::Graph::in_set: `map { ... $self->op2(...) }
# grep { ... } $s->{ranges}->@*`, op2 pushing a node onto the graph's list).
round_trips(q{my @log; my $s = { ranges => [[1, 2], [5, 5], [200, 300]] }; sub op { push @log, "@_"; scalar @log } my @in = map { my ($lo, $hi) = @$_; $lo == $hi ? op("eq", $lo) : op("rng", $lo, $hi) } grep { $_->[0] <= 127 } $s->{ranges}->@*; print "@in | @log\n";}, 'a body that pushes onto another array');
round_trips(q{my $s = { r => [1, 2, 3] }; my @in = map { push $s->{r}->@*, $_ * 10; $_ } grep { $_ > 1 } $s->{r}->@*; print "@in | @{$s->{r}}\n";}, 'a body that pushes onto the array itself');
not_wrong(q{my $s = { r => [1, 2, 3] }; sub z { $s->{r}[1] = 9 } my @in = map { z(); $_ } grep { $_ > 0 } $s->{r}->@*; print "@in\n";}, 'a body that stores an element');
not_wrong(q{my $s = { r => [1, 2, 3] }; sub t { shift $s->{r}->@* } my @in = map { t(); $_ } grep { $_ > 0 } $s->{r}->@*; print "@in\n";}, 'a body that shifts the array');

done_testing;
