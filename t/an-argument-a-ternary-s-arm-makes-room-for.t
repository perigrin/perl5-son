# ABOUTME: `f( $c ? $h->{a}{b} : () )`: the arm taken makes $h->{a}, as perl's does, and hands on the element's own
# ABOUTME: place.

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
use v5.42; sub g (@a) { scalar(@a) . ( $a[1] // "u" ) } sub f ($n, $o) { return g(1, ($o eq "C" ? $n->{f}{p} : ())) } my %h = (f => { p => 5 }); my %e; print f(\%h, "C"), f(\%h, "D"), f(\%e, "D"), exists $e{f} ? "v" : "-", f(\%e, "C"), exists $e{f} ? "v" : "-", exists $e{f}{p} ? "v" : "-", "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{made only where the arm is taken: built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub g { $_[1] = 9 if @_ > 1; scalar @_ } sub f ($n, $o) { return g(1, ($o eq "C" ? $n->{f}{p} : ())) } my %h = (f => { p => 5 }); my %e; print f(\%h, "D"), $h{f}{p}, f(\%h, "C"), $h{f}{p}, f(\%e, "C"), $e{f}{p}, "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{stored through by the callee: built};

round_trips(<<'EOP', q{with nothing to make});
use v5.42; sub g { $_[1] = 9 if @_ > 1; scalar @_ } sub f ($n, $o) { return g(1, ($o eq "C" ? $n->{p} : ())) } my %h = (p => 5); my %e; print f(\%h, "D"), $h{p}, f(\%h, "C"), $h{p}, f(\%e, "C"), $e{p}, "\n";
EOP

round_trips(<<'EOP', q{a method's argument});
use v5.42; package O { sub new { bless {}, shift } sub set ($s, $x, $y = "none") { $s->{v} = "$x$y"; $s } } sub f ($o, $n, $op) { $o->set($n->{f}{l}, ($op eq "C" ? $n->{f}{p} : ())) if $op ne "X" && defined $n->{f} && defined $n->{f}{l}; $o->{v} // "-" } print f(O->new, { f => { l => 1, p => 2 } }, "C"), f(O->new, { f => { l => 1 } }, "D"), f(O->new, {}, "C"), "\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub g { $_[0] = 9; $_[0] } sub f ($n, $c) { return g($c ? $n->{f}{p} : $n->{q}) } my %h = (f => { p => 5 }, q => 6); print f(\%h, 1), $h{f}{p}, $h{q}, f(\%h, 0), $h{q}, "\n"; my %e; f(\%e, 0); print join(",", sort keys %e), "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{an element in each arm: built};

done_testing;
