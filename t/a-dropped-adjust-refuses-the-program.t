# ABOUTME: An ADJUST block B::SoN cannot translate refuses the program by name on the wire
# ABOUTME: (start_up), instead of a warning and an object constructed without it.
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);

# THE DEFECT (found by chalk's llvm-adjust-runs-its-branches.t): an ADJUST whose
# last statement is an if/else was refused (fail-closed, af72394a), and the
# refusal only warned "constructed WITHOUT it": chalk built N without its
# ADJUST and printed `` for perl's `bigsmall`, silently.
my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl"; open my $o, '>', $f or die $!; print $o $src; close $o;
    return JSON::PP->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,json $f 2>/dev/null) );
}
my $w = wire('use v5.42; use experimental "class"; class N { field $x :param; field $y; ADJUST { if ($x > 1) { $y = "big" } else { $y = "small" } } method y { $y } } print N->new(x => 2)->y, N->new(x => 0)->y, "\n";');
like( $w->{start_up} // '', qr/\AGAP: .*ADJUST/, 'a dropped ADJUST refuses the program on the wire, by name' );

# (an ADJUST it translates refuses nothing)
$w = wire('use v5.42; use experimental "class"; class N { field $y; ADJUST { $y = 5 } method y { $y } } print N->new->y, "\n";');
is( $w->{start_up}, undef, 'an ADJUST on the wire refuses nothing' );
done_testing;
