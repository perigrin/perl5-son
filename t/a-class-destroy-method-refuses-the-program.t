# ABOUTME: A `method DESTROY` of a class refuses the program by name (no wire is written):
# ABOUTME: perl runs it when the last reference goes, and nothing on the wire ever would.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# THE DEFECT (sixth final audit, U6: u/uj34): `class P { method DESTROY {
# push @log, "d$n" } } { my $o = P->new(n => 1) } say "@log"` printed an
# empty line for perl's `d1`. A package's `sub DESTROY` is refused (chalk's
# W8 sees its bless); a class builds its objects with no bless, so its
# DESTROY went by unseen. It is refused here, where the class is read.
my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl"; open my $o, '>', $f or die $!; print $o $src; close $o;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), do { local ( @ARGV, $/ ) = "$dir/err"; <> } );
}
my ( $w, $err ) = wire('use v5.38; use experimental "class"; my @log; class P { field $n :param; method DESTROY { push @log, "d$n" } } { my $o = P->new(n => 1); } say "@log";');
is( $w, undef, 'a class DESTROY: no wire' );
like( $err, qr/^B::SoN: GAP: P's DESTROY method/m, '... refused by name' );

# (a class with no DESTROY refuses nothing)
( $w, $err ) = wire('use v5.38; use experimental "class"; class P { field $n :param; method n { $n } } say P->new(n => 1)->n;');
ok( $w, 'a class with no DESTROY refuses nothing' ) or diag $err;
done_testing;
