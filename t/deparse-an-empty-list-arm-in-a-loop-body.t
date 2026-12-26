# ABOUTME: `E // ()`, `E || ()`, `E && ()` in a map or foreach body, in list context, yield E or nothing
# ABOUTME: (the choice the main walk makes), not a refusal: the empty arm pushes no value.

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




# (FOUND SELF-HOSTING: Chalk::IR::Serialize::JSON::from_json,
# `map { $_->{list} // () } values %CONTEXT_COPY`)
round_trips( 'use v5.36; my @l = ({list => 1}, {}, {list => 0}); my @k = map { $_->{list} // () } @l; print scalar(@k), " @k\n";', 'a dor in a map' );
round_trips( 'use v5.36; my @l = (1, 0, 2); my @k = map { $_ || () } @l; print "@k\n";', 'an or in a map' );
round_trips( 'use v5.36; my @l = (1, 0, 2); my @k = map { $_ && () } @l; print scalar(@k), "\n";', 'an and in a map' );
round_trips( 'use v5.36; my @l = ({list => 5}, {}); my @o; for my $h (@l) { push @o, ($h->{list} // ()) } print scalar(@o), " @o\n";', 'a dor in a foreach body' );
round_trips( 'use v5.36; my @l = ({list => "x"}, {}); for my $k (sort map { $_->{list} // () } @l) { print "$k\n" }', 'the shape of from_json, over an array (the deparser does not yet spell a store into an alias of values)' );
done_testing;
