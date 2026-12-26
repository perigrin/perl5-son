# ABOUTME: A signature default with an effect refuses on a parameter a reference is
# ABOUTME: taken to: demoted, its first store was given a `my` that masked it.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
# ABOUTME: A whole-aggregate assignment in a branch arm, in a loop or straight-line, round
# ABOUTME: trips: each assigned version is its own variable and an array merge stays an array.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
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


# The emission must also be QUIET: a second `my @e` in one scope is a "masks
# earlier declaration" warning, and the masked variable is the defect.
sub emits_quietly ($src, $name) {
    my $d = SoN::Deparse->new;
    my $out = $d->render(graph_of($src) // {}) // return fail "$name: renders";
    my $f = "$dir/q." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $out; close $fh;
    my $err = qx(/usr/bin/timeout 10 $^X $f 2>&1 >/dev/null); unlink $f;
    is $err, '', "$name: the emission warns nothing";
}


graph_of('use v5.36; our $c=0; sub g { $c++; 5 } sub f ($x = g()) { my $r = \$x; if ($x > 2) { $x = 0 } "$$r" } print f(), f(9), f(1), " c=$c\n";');
like producer_stderr(), qr/signature default with an effect, on a parameter a reference is taken to/,
    'a referenced parameter with an effectful default refuses';
round_trips('use v5.36; our $c=0; sub g { $c++; 5 } sub f ($x = g()) { $x + 1 } print f(), f(1), " c=$c\n";',
    'an unreferenced parameter with an effectful default still lowers');
round_trips('use v5.36; our $c=0; sub g { $c++; 5 } sub f ($x = g()) { my @r; for my $i (1..2) { my $x = $i; push @r, $x } "@r $x" } print f(), " c=$c\n";',
    'an inner my shadowing a defaulted parameter');

# A PARAMETER PASSED TO A CALL is demoted, and its entry store is the
# signature's: a later store into it is no declaration (`my $c` masked the
# parameter; chalk's IR::Analysis::_element_repr).
round_trips('use v5.42; sub g ($x) { "g$x" } sub f ($c) { $c = g($c); return g($c) } print f(1), "\n";',
    'a demoted parameter stored into again');
{
    my $out = SoN::Deparse->new->render(
        graph_of('use v5.42; sub g ($x) { "g$x" } sub f ($c) { $c = g($c); return g($c) } print f(1), "\n";')) // '';
    my $f = "$dir/m.pl";
    open my $fh, '>', $f or die $!; print $fh $out; close $fh;
    unlike scalar(qx($^X -c $f 2>&1)), qr/masks earlier declaration/,
        'a demoted parameter stored into again: no second my';
}

done_testing;
