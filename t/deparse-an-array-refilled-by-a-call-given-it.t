# ABOUTME: `@r = f(\@r)->@*`: the elements f's array holds, be it @r itself, are copied before @r is cleared.
# ABOUTME: So it is built.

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

round_trips(<<'EOP', q{a new array of its elements});
use v5.42; sub fold ($r) { return [ map { [ $_->[0], $_->[1] + 1 ] } @$r ] } sub f ($i) { my @r = ([1, 2], [3, 4]); if ($i) { @r = +(fold(\@r))->@* } return join ",", map { "$_->[0]-$_->[1]" } @r } print f(0), " ", f(1), "\n";
EOP

round_trips(<<'EOP', q{the array itself, an element's reference kept});
use v5.42; my $keep; sub same ($r) { $keep = \$r->[0]; return $r } sub f { my @r = (1, 2, 3); @r = same(\@r)->@*; $r[0] = 9; $$keep .= "k"; return "@r $$keep" } print f(), "\n";
EOP

round_trips(<<'EOP', q{some of its elements, a reference to one kept});
use v5.42; my $keep; sub less ($r) { $keep = \$r->[1]; return [ $r->[1], $r->[2] ] } sub f { my @r = (1, 2, 3); @r = less(\@r)->@*; $r[0] = 9; return "@r $$keep" } print f(), "\n";
EOP

done_testing;
