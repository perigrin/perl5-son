# ABOUTME: An op whose op-map row builds no node and which no handler takes is refused by
# ABOUTME: name, by the rule in the walk, not by a list of the ops known to need it.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (sixth final audit, U2). cmpchain_dup had a row and no handler:
# the generic tail built nothing and only ops listed in %UNBUILT_OP_GAP were
# refused, so `1 < $x < 3` was lowered as `1 < 3`. Now any row with no node
# that reaches the tail, any branch op no case takes, and any op nothing
# handles is a GAP. `dump` is one such row: it was dropped without a word.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub stderr_of ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!; print $o $src; close $o;
    scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null);
}

like stderr_of('my $x = shift; print "a\n"; CORE::dump() if $x; print "b\n";'),
    qr/GAP: `dump` has an op-map row but no handler/, 'dump is refused by name';

done_testing;
