# ABOUTME: The type passes in C work on type numbers: over every pair of types, their subtype, join
# ABOUTME: and meet are the very objects SoN::MOP::Type gives, a class's object and unions of them too.
use v5.42;
use Test::More;
use SoN;

open my $h, '<', 't/data/type-lattice.tsv' or die $!;
my %names = map { ( ( split /\t/ )[0] => 1 ) } <$h>;
my @types = map { SoN::MOP::Type->named($_) } sort keys %names;
is( scalar @types, 51, 'the types' );
my ( $base, $foo, $bar ) = map { SoN::MOP::Type->object(@$_) } ['Base'], [qw(Foo Base)], [qw(Bar Base)];
push @types, $base, $foo, $bar, $foo->join($bar), $foo->maybe, $foo->join($bar)->maybe, $foo->join( SoN::MOP::Type->named('Str') );
my sub either (@names) { return SoN::MOP::Type->either( map { ref $_ ? $_ : SoN::MOP::Type->named($_) } @names ) }
push @types, either('True'), either('False'), either(qw(Int ArrayRef)), either(qw(Num HashRef Undef)), either(qw(False Int)), either(qw(Num Inf)), either('Blessed[Ref[Hash]]'), either( $foo, qw(Int ArrayRef) );

my @wrong;
for my $l (@types) {
    for my $r (@types) {
        push @wrong, $l->name . ' <: ' . $r->name   if SoN::XS::type_is_subtype( $l, $r ) ne $l->is_subtype($r);
        push @wrong, $l->name . ' join ' . $r->name if SoN::XS::type_join( $l, $r ) != $l->join($r);
        push @wrong, $l->name . ' meet ' . $r->name if SoN::XS::type_meet( $l, $r ) != $l->meet($r);
    }
}
is( "@wrong[0 .. ($#wrong > 9 ? 9 : $#wrong)]", '', 'every pair' );
ok( !eval { SoN::XS::type_join( $types[0], bless {}, 'Foo' ); 1 }, 'an object that is no type' );
like( $@, qr/not a type/, 'is refused' );

done_testing;
