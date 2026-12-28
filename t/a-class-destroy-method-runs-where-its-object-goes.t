# ABOUTME: A `method DESTROY` of a class: the wire says where the object goes (a ScopeDrop),
# ABOUTME: as for a package's `sub DESTROY`, and a class with none has no ScopeDrop.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# (A class builds its objects with no bless, so its DESTROY went by unseen,
# and `class P { method DESTROY { push @log, "d$n" } } { my $o = P->new(n => 1) }
# say "@log"` printed an empty line for perl's `d1`; then it was refused.)
my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl"; open my $o, '>', $f or die $!; print $o $src; close $o;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), do { local ( @ARGV, $/ ) = "$dir/err"; <> } );
}
my ( $w, $err ) = wire('use v5.38; use experimental "class"; my @log; class P { field $n :param; method DESTROY { push @log, "d$n" } } { my $o = P->new(n => 1); } say "@log";');
ok( $w, 'a class DESTROY: a wire' ) or diag $err;
sub drops ($w) { return scalar grep { $_->{op} eq 'ScopeDrop' } map { $_->{nodes}->@* } values $w->{methods}->%* }
ok( drops($w) > 0, '... which says where its object goes' );

# (a class with no DESTROY refuses nothing)
( $w, $err ) = wire('use v5.38; use experimental "class"; class P { field $n :param; method n { $n } } say P->new(n => 1)->n;');
ok( $w, 'a class with no DESTROY refuses nothing' ) or diag $err;
is( drops($w), 0, '... and has no ScopeDrop' );
done_testing;
