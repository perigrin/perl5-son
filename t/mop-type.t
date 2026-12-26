# ABOUTME: A type is one object: over every pair of names, its subtype, join and meet are the
# ABOUTME: stamp's, and Sereal's FREEZE and THAW give the same object back.
use v5.42;
use Test::More;
use Sereal::Encoder ();
use Sereal::Decoder ();
use SoN::IR::Stamp;
use SoN::MOP::Type;

my $T = 'SoN::MOP::Type';
my @names = sort keys SoN::IR::Stamp::lattice_parents()->%*;
is( scalar @names, 28, 'the names of the lattice' );
push @names, grep { my $n = $_; eval { SoN::IR::Stamp->new( type => $n ) } } map { "Maybe[$_]" } @names;

my @wrong;
for my $l (@names) {
    for my $r (@names) {
        my ( $L, $R ) = map { $T->named($_) } $l, $r;
        my ( $sl, $sr ) = map { SoN::IR::Stamp->new( type => $_ ) } $l, $r;
        push @wrong, "$l <: $r" if !!$L->is_subtype($R) ne !!$sl->is_subtype_of($sr);
        push @wrong, "$l join $r" if $L->join($R) != $T->named( $sl->join($sr)->type );
        push @wrong, "$l meet $r" if $L->meet($R) != $T->named( $sl->meet($sr)->type );
    }
}
is( "@wrong[0 .. ($#wrong > 9 ? 9 : $#wrong)]", '', 'every pair of ' . @names . ' names: the subtype, the join and the meet' );

my @types = map { $T->named($_) } @names, @names;
my $wire  = Sereal::Encoder->new( { protocol_version => 5, canonical => 1, no_shared_hashkeys => 1, freeze_callbacks => 1 } )->encode( \@types );
my $back  = Sereal::Decoder->new->decode($wire);
is( scalar( grep { $types[$_] != $back->[$_] } 0 .. $#types ), 0, 'each comes back from Sereal as the one object it was' );

done_testing;
