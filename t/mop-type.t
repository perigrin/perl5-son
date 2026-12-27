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

# A CLASS'S OBJECT: the class and what it inherits from; or one of several classes'.
my $base = $T->object('Base');
my $foo  = $T->object( 'Foo', 'Base' );
my $bar  = $T->object( 'Bar', 'Base' );
my ( $str, $undef, $int, $object ) = map { $T->named($_) } qw(Str Undef Int Object);
is( $foo->name,  'Object[Foo]', "a class's object" );
is( $foo->class, 'Foo',         '... says its class' );
ok( $foo == $T->object( 'Foo', 'Base' ), '... is one object' );
ok( $foo != $T->object('Foo'), "... and not another program's Foo, which inherits from nothing" );
ok( $foo->is_subtype($base) && $foo->is_subtype($object) && $foo->is_subtype( $T->named('Ref') ), '... below its parent, and Object' );
ok( !$base->is_subtype($foo) && !$foo->is_subtype($bar), '... and not the other way, nor across' );
is( $foo->join($bar)->name, 'Object[Bar]|Object[Foo]', 'one of two classes' );
ok( $foo->join($bar) == $bar->join($foo), '... in either order' );
ok( $foo->is_subtype( $foo->join($bar) ) && $foo->join($bar)->is_subtype($base), '... above each, below their parent' );
ok( $foo->join($base) == $base,     'a class and its parent: the parent' );
ok( $foo->join($object) == $object, 'a class and any object: any object' );
is( $foo->join($undef)->name, 'Maybe[Object[Foo]]', 'or undef' );
is( $foo->join($undef)->join($bar)->name, 'Maybe[Object[Bar]|Object[Foo]]', 'two classes, or undef' );
is( $foo->join($str)->name, 'Object[Foo]|Str', 'an object or a string' );
ok( $foo->join($int)->join($str) == $foo->join($str), '... whose plain members join as ever' );
ok( $int->join($foo)->join( $T->named('ArrayRef') ) == $T->named('Scalar'), '... to one, which may take all' );
ok( $foo->plain == $object && $foo->join($bar)->plain == $object, 'the plain type of either is Object' );
ok( $foo->join($str)->plain == $T->named('Scalar') && $int->plain == $int, '... of a mixed one what they join to, of a plain one itself' );
ok( $foo->is('Object') && $foo->join($undef)->is('Maybe[Object]') && !$foo->is('BlessedRef'), 'is asks the plain type' );
ok( $foo->meet($bar) == $T->named('None') && $foo->meet($base) == $foo, 'meet' );
ok( $foo->join($bar)->meet($foo) == $foo && $foo->join($undef)->meet($object) == $foo, '... of a union, member by member' );
{
    my $many = $T->object('C0');
    $many = $many->join( $T->object("C$_") ) for 1 .. 7;
    is( scalar $many->members->@*, 8, 'eight classes are kept apart' );
    ok( $many->join( $T->object('C8') ) == $object, '... nine are an Object' );
}
for my $t ( $foo, $foo->join($bar), $foo->join($bar)->join($undef), $foo->join($str) ) {
    ok( ref($t)->THAW( 'Sereal', $t->FREEZE('Sereal') ) == $t, $t->name . ' thaws to itself' );
}

done_testing;
