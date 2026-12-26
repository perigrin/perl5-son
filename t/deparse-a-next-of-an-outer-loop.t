# ABOUTME: `next LABEL`: the label is the loop's own statement's, whatever statements its list holds; and
# ABOUTME: `next LABEL unless C` in an if is an edge to that loop, as `next LABEL if C` is.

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

round_trips(<<'EOP', q{a grep block of two statements in the list});
use v5.42; sub f (@l) { my @o; T: for my $t (grep { my $x = $_; $x > 1 } @l) { for my $u (1 .. 3) { next T if $u == $t; push @o, "$t$u" } push @o, "e" } return "@o" } print f(1, 2, 4, 3), "\n";
EOP

round_trips(<<'EOP', q{a labelled loop in the list, a last});
use v5.42; my @o; A: for my $t (map { my $x = $_; B: for my $y (1, 2) { next B if $y == 1; $x += $y } $x } 1 .. 3) { for my $u (3, 5) { last A if $u == $t; push @o, "$t$u" } } print "@o\n"; X: for my $i (1 .. 3) { if ($i) { Y: for my $j (1 .. 3) { next X if $j == 2; print "$i$j " } } } print "\n";
EOP

round_trips(<<'EOP', q{unless, in an if in a while});
use v5.42; sub f (@l) { my @o; T: for my $t (@l) { my @q = (1 .. 4); while (defined(my $n = shift @q)) { if ($n > 2) { next T unless $t > 1; next } push @o, "$t$n" } push @o, "e$t" } return "@o" } print f(1, 2, 3), "\n";
EOP

round_trips(<<'EOP', q{unless, in an if in a foreach});
use v5.42; sub f (@l) { my @o; T: for my $t (@l) { for my $n (1 .. 4) { if ($n > 2) { next T unless $t > 1; next } push @o, "$t$n" } push @o, "e$t" } return "@o" } print f(1, 2, 3), "\n";
EOP

round_trips(<<'EOP', q{a last});
use v5.42; sub f (@l) { my @o; T: for my $t (@l) { my @q = (1 .. 4); while (defined(my $n = shift @q)) { if ($n > 2) { last T if $t > 2; push @o, "k"; next } push @o, "$t$n" } push @o, "e$t" } return "@o" } print f(1, 2, 3, 4), "\n";
EOP

round_trips(<<'EOP', q{after an || of conditions});
use v5.42; sub f (@l) { my @o; T: for my $t (@l) { my @q = (1 .. 4); my %s; while (defined(my $n = shift @q)) { next if $s{$n}++; if ($n > 2 && $n < 9 || $n == 7) { next T unless $t > 1; next; } next if $n == 1; push @q, grep { $_ < 5 } $n + 1; } push @o, "e$t" } return "@o" } print f(1, 2, 3), "\n";
EOP

round_trips(<<'EOP', q{values either side of it});
use v5.42; sub f (@l) { my @o; T: for my $t (@l) { for my $n (1 .. 4) { my $k = 0; if ($n > 1) { $k++; push @o, "a"; next T unless $t > 1; $k += 2; push @o, "k$k" } push @o, "$t$n$k" } push @o, "e$t" } return "@o" } print f(1, 2, 3), "\n";
EOP

round_trips(<<'EOP', q{C || next LABEL});
use v5.42; sub f ($c, @l) { my @o; my $k = 0; T: for my $t (@l) { for my $n (1 .. 3) { if ($n > 1) { $k = $n * 10; $c->($t) || next T; $k++ } push @o, "$t$n$k" } push @o, "e$k" } return "@o $k" } print f(sub ($x) { $x != 2 }, 1, 2, 3), "\n";
EOP

done_testing;
