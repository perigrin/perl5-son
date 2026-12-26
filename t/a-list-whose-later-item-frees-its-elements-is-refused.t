# ABOUTME: A list that flattens an array beside a later item seen to remove its elements is refused by name:
# ABOUTME: perl reads freed scalars there. One that only adds to it, or removes from another array, is taken as pushed.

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

round_trips(<<'EOP', q{another array shifted, this one grown});
my $r = [1, 2]; my $s = [5]; sub c { shift @$s; push @$r, 3; "c" } for my $e (@$r, c()) { print "$e," } print "\n";
EOP
round_trips(<<'EOP', q{a copy shifted, the array grown});
my $r = [1, 2]; use v5.42; sub g ($r) { my @q = @$r; shift @q; push @$r, 7; "g" } sub f ($r) { my @o; for my $e (@$r, g($r)) { push @o, $e } "@o" } print f($r), "\n";
EOP
graph_of(<<'EOP');
my $r = [1, 2]; sub c { shift @$r; "c" } for my $e (@$r, c()) { print "$e," } print "\n";
EOP
like producer_stderr(), qr/GAP: an array flattened into a list .* may remove its elements/, q{through a reference};
graph_of(<<'EOP');
my @x = (1, 2); sub c { shift @x; "c" } for my $e (@x, c()) { print "$e," } print "\n";
EOP
like producer_stderr(), qr/GAP: an array flattened into a list .* may remove its elements/, q{a my array};
graph_of(<<'EOP');
our @x = (1, 2); sub c { @x = (); "c" } for my $e (@x, c()) { print "$e," } print "\n";
EOP
like producer_stderr(), qr/GAP: an array flattened into a list .* may remove its elements/, q{a package array emptied};
graph_of(<<'EOP');
our $r = [1, 2]; sub c { splice @$r, 0, 1; "c" } my @l = map { $_ } @$r, c(); print "@l\n";
EOP
like producer_stderr(), qr/GAP: an array flattened into a list .* may remove its elements/, q{a map over a package reference};
graph_of(<<'EOP');
my $r = [1, 2]; for my $e (@$r, shift(@$r)) { print "$e," } print "\n";
EOP
like producer_stderr(), qr/GAP: an array flattened into a list .* may remove its elements/, q{shifted in the list itself};

done_testing;
