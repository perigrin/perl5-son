# ABOUTME: `return ( $n, sort ... )`: the sorted list for a list, and undef (what perl's sort pushes there) for one
# ABOUTME: value.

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

round_trips(<<'EOP', q{last, of keys});
use v5.42; sub f (@a) { my %k = map { ($_ => 1) } @a; return (@a > 2 ? 1 : 0, sort keys %k) } my ($w, @k) = f(3, 1, 2); print "$w @k\n"; my @l = f("b", "a"); print "@l\n";
EOP

round_trips(<<'EOP', q{last, numeric and descending});
use v5.42; sub f (@a) { return ("n", sort { $b <=> $a } @a) } my @l = f(3, 1, 2); print "@l\n"; print join(",", f(1, 5)), "\n";
EOP

round_trips(<<'EOP', q{first});
use v5.42; sub f (@a) { return (sort(@a), "z") } my @l = f(3, 1, 2); print "@l\n"; my $s = f(1); print "$s\n";
EOP

round_trips(<<'EOP', q{last, called for one value});
use v5.42; sub f (@a) { return ("z", sort @a) } my @l = f(3, 1, 2); print "@l\n"; my $s = f(1); print defined $s ? "d" : "u", "\n";
EOP

done_testing;
