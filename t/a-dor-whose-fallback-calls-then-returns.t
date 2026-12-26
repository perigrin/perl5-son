# ABOUTME: `E // return X` whose X calls or allocates: the fallback runs, and leaves, only where E is
# ABOUTME: undefined; E is the value on the path that goes on.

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

round_trips(q{my $n = 0; sub g { $n++; "g$n" } sub f { my ($x) = @_; my $u = ($x // [])->[0] // return join '-', g(), g(); "u$u" } print f([1]), f([]), f(undef), f([0]), " $n\n";},
    'a returned value that calls');
round_trips(q{sub f { my ($x) = @_; my $u = $x // return [1, 2]; [$u] } print scalar(f()->@*), f(5)->[0], "\n";},
    'a returned value that allocates');
round_trips(q{my @log; sub f { my ($x) = @_; my $u = $x // do { push @log, "none"; return "early" }; push @log, $u; "late$u" } print f(1), f(undef), f(0), " @log\n";},
    'a block that stores, then returns');
round_trips(q{sub g { "[@_]" } sub f { my ($x, $y) = @_; my $r = ''; $r .= $x // return g("x", $y); $r .= $y // return g("y", $x); $r } print f(1, 2), f(undef, 2), f(1), "\n";},
    'two of them');
round_trips(q{sub g { "[@_]" } sub f { for my $x (@_) { my $v = $x // return g("hole"); print "$v;" } "end" } print f(1, 2), f(1, undef, 3), "\n";},
    'in a loop');
round_trips(q{sub g { @_ } sub f { my ($x) = @_; $x // return g(7, 8); "on$x" } my @l = f(undef); print "@l ", scalar(f(1)), "\n";},
    'in void context, returning a list');

round_trips(q{my $n = 0; my @l; sub g { $n++ } sub f { my ($x) = @_; $x // g(); $x // push @l, 1; return $n . @l } print f(1), f(undef), f(0), "\n";},
    q{a fallback that calls, in void context, returns nothing and runs only where E is undefined});

done_testing;
