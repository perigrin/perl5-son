# ABOUTME: A node's stamp on the wire is its type itself, a SoN::MOP::Type: decoded, every node of
# ABOUTME: one type holds the same object, and SoN::Wire::by_name gives a copy that names them.
use v5.42;
use Test::More;
use File::Temp ();
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Wire ();

my $f = File::Temp->new( SUFFIX => '.pl' );
print $f 'my $i = 4; my $s = "a"; my @l = ( $i + 1, 7, undef ); print "$s$i @l\n";';
close $f;
my $bytes = qx($^X -Mblib -MO=-q,SoN,sereal $f 2>/dev/null);
my $wire  = Sereal::Decoder->new->decode($bytes);
my @nodes = $wire->{methods}{'main::__PROGRAM__'}{nodes}->@*;

my @stamps = grep { defined } map { $_->{stamp} } @nodes;
cmp_ok( scalar @stamps, '>', 5, 'nodes with a stamp' );
is( scalar( grep { !( $_ isa SoN::MOP::Type ) } @stamps ), 0, 'each a type' );
my @int = grep { $_ == SoN::MOP::Type->named('Int') } @stamps;
cmp_ok( scalar @int, '>', 1, 'two Ints, one object' );

my @named = SoN::Wire::by_name($wire)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
is( scalar( grep { ( $_->{stamp} // '' ) eq 'Int' } @named ), scalar @int, 'by_name: their name' );
ok( $wire->{methods}{'main::__PROGRAM__'}{nodes}[ $_->{id} ] != $_, 'in a copy' ) for $named[0];

done_testing;
