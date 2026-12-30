# ABOUTME: An ADJUST block B::SoN cannot translate refuses the program by name (no wire is
# ABOUTME: written), instead of a warning and an object constructed without it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# THE DEFECT (found by chalk's llvm-adjust-runs-its-branches.t): an ADJUST whose
# last statement is an if/else was refused (fail-closed, af72394a), and the
# refusal only warned "constructed WITHOUT it": chalk built N without its
# ADJUST and printed `` for perl's `bigsmall`, silently. (That one translates now;
# a return two ternaries deep does not.)
my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl"; open my $o, '>', $f or die $!; print $o $src; close $o;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), do { local ( @ARGV, $/ ) = "$dir/err"; <> } );
}
my ( $w, $err ) = wire('use v5.42; use experimental "class"; class N { field $x :param; field $y; ADJUST { $y = ( $x > 1 ? ( $x > 4 ? (return) : 2 ) : $x ) + 10 } method y { $y } } print N->new(x => 2)->y, N->new(x => 0)->y, "\n";');
is( $w, undef, 'an ADJUST it cannot translate: no wire' );
like( $err, qr/^B::SoN: .*GAP: .*ADJUST/m, '... refused by name' );

# (an ADJUST it translates refuses nothing)
( $w, $err ) = wire('use v5.42; use experimental "class"; class N { field $y; ADJUST { $y = 5 } method y { $y } } print N->new->y, "\n";');
ok( $w, 'an ADJUST on the wire refuses nothing' ) or diag $err;
done_testing;
