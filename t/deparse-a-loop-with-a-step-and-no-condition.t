# ABOUTME: `for (my $i = 0; ; $i++)` and `while (1) { ... } continue { ... }` with a next or a last: loops, told from a bare
# ABOUTME: block and its continue by the `unstack` that takes them round.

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

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; for (my $i = 0; ; $i++) { next if $i == 1; last if $i > 3; print $i } print "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a next and a last: built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; T: for my $t (1 .. 3) { for (my $c = $t; ; $c = $c * 2) { next T unless $c; last if $c > 8; next T if $c == 6; print "$t:$c " } print "end$t " } print "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a next of the loop around it: built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; for (my $i = 0; ; $i++) { last if $i > 2; print $i } print "\n"; my $j = 0; for (;;) { $j++; next if $j == 2; last if $j > 3; print $j } print "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{and one with nothing in its brackets: built};

round_trips(<<'EOP', q{left by a return});
use v5.42; sub f ($n) { for (my $i = 0; ; $i += 2) { return $i if $i >= $n; next if $i == 2; print $i } } print f(5), "\n";
EOP

round_trips(<<'EOP', q{a while with a continue});
use v5.42; my $i = 0; while (1) { last if $i > 4; next if $i == 2; print $i } continue { $i++ } print "\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub f ($s, $b) { my @o; TIE: for my $t (@$s) { for (my $c = $t; ; $c = $b->($c)) { next TIE unless defined $c; last if $c > 8; next TIE if $c == 6; push @o, "$t:$c" } push @o, "end$t"; my $w = 0; while ($w < 3) { $w++; next TIE if $w == $t; } push @o, "w$t" } return "@o" } print f([1 .. 5], sub ($x) { $x == 5 ? undef : $x * 2 }), "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a step that calls a code value, a labelled next, a while after: built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; my $i = 0; my @o; while (1) { $i++; if ($i == 2) { next } last if $i > 4; push @o, $i } continue { push @o, "c$i"; $i++ if $i == 3 } print "@o\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a next in an if, a continue of two statements: built};

done_testing;
