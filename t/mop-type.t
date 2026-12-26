# ABOUTME: A type is one object: over every pair of types, its subtype, join and meet are the
# ABOUTME: expected ones, and Sereal's FREEZE and THAW give the same object back.
use v5.42;
use Test::More;
use Sereal::Encoder ();
use Sereal::Decoder ();
use SoN::MOP::Type;

my $T = 'SoN::MOP::Type';

# Each line: a type, another, whether the first is a subtype of the second, their join, their meet.
open my $h, '<', 't/data/type-lattice.tsv' or die $!;
my ( %names, @wrong );
while ( my $line = <$h> ) {
    chomp $line;
    my ( $l, $r, $below, $join, $meet ) = split /\t/, $line;
    $names{$l} = 1;
    my ( $L, $R ) = map { $T->named($_) } $l, $r;
    push @wrong, "$l <: $r"   if !!$L->is_subtype($R) ne !!$below;
    push @wrong, "$l join $r" if $L->join($R) != $T->named($join);
    push @wrong, "$l meet $r" if $L->meet($R) != $T->named($meet);
}
is( scalar( keys %names ), 51, 'the types' );
is( "@wrong[0 .. ($#wrong > 9 ? 9 : $#wrong)]", '', 'every pair: the subtype, the join and the meet' );

my @types = map { $T->named($_) } sort( keys %names ), sort keys %names;
my $wire  = Sereal::Encoder->new( { protocol_version => 5, canonical => 1, no_shared_hashkeys => 1, freeze_callbacks => 1 } )->encode( \@types );
my $back  = Sereal::Decoder->new->decode($wire);
is( scalar( grep { $types[$_] != $back->[$_] } 0 .. $#types ), 0, 'each comes back from Sereal as the one object it was' );

ok( !eval { $T->named($_); 1 }, "no type is named '$_'" ) for 'Nope', 'Maybe[None]', 'Maybe[Scalar]', 'Maybe[Nope]', 'Maybe[Maybe[Int]]', '';

done_testing;
