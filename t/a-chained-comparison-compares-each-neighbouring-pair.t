# ABOUTME: `a < b < c` is `a < b && b < c` with b read once and c only where the first
# ABOUTME: holds (cmpchain_dup, cmpchain_and); off the main walk the chain is refused by name.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U2: ug08, ug09, uh22-uh33). The two ops had an
# op-map row and no handler: cmpchain_dup built nothing and the branch-skip
# stepped over cmpchain_and, so `1 < $x < 3` was lowered as `1 < 3`.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }
sub stderr_of ($src) { my $f = file($src); scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null) }

sub round_trips ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

round_trips($_) for
    'use v5.38; my $x = 3; say 1 < $x < 3 ? "y" : "n"; say 1 < $x < 5 ? "y" : "n";',
    'use v5.38; my $x = 3; say 3 == $x == 1 ? "y" : "n"; my $y = 1 < $x <= 3; say "[$y]";',
    'use v5.38; my $x = 2; my $s = 1 < $x < 2; say "[$s]"; my $t = 3 < $x < 9; say "[$t]";',
    'use v5.38; my $x = "b"; say "a" lt $x lt "c" ? "y" : "n", "a" lt $x lt "b" ? "y" : "n", "a" ne $x ne "b" ? "y" : "n";',
    'use v5.38; my ($a, $b, $c, $d) = (1, 2, 3, 2); say $a < $b < $c < $d ? "y" : "n"; say $a < $b <= $d < $c ? "y" : "n";',
    'use v5.38; my $x = 3; say "in" if 1 < $x < 5; say "out" unless 1 < $x < 3;';

# in a loop body or an arm: lowered, or refused by name -- never dropped
for my $src (
    'use v5.38; my $x = 3; for my $i (1, 2) { say 1 < $x < $i ? "y" : "n" }',
    'use v5.38; my $x = 3; if ($x) { say 1 < $x < 5 ? "y" : "n" }') {
    if ( stderr_of($src) =~ /GAP: [^\n]*cmpchain/ ) { pass "refused by name: $src" }
    else { round_trips($src) }
}

# a later operand that calls runs once: the link's value is a Phi at the join, as
# any value `and` whose arm calls (uh31; refused until that `and` stopped running
# its arm's calls twice)
round_trips($_) for
    'use v5.38; my $n = 0; sub t { $n++; say "t$_[0]"; $_[0] } say t(1) < t(2) < t(3) ? "y" : "n", $n;',
    'use v5.38; sub t { say "t$_[0]"; $_[0] } my $v = t(3) < t(2) < t(1); say "[$v]"; my $w = t(1) < t(2) < t(3); say "[$w]";';

done_testing;
