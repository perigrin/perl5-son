# ABOUTME: On the wire a method's $self and what a class's constructor makes are objects of that class
# ABOUTME: or one below it; a package's `new`, and a variable only called $self, are not said to be.
use v5.42;
use Test::More;
use File::Temp ();
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $T = 'SoN::MOP::Type';
my ( $FOO, $BAR ) = ( $T->object('Foo'), $T->object( 'Bar', 'Foo' ) );

# types($program, $sub, $want) -> the types of the nodes $want picks in a sub's graph.
sub types ( $program, $sub, $want ) {
    my $f = File::Temp->new( SUFFIX => '.pl' );
    print $f "use v5.42; use experimental 'class';\n$program\n";
    close $f;
    my @out;
    for my $pp ( 0, 1 ) {
        local $ENV{SON_PP} = $pp;
        my $wire = Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $f 2>/dev/null) );
        my @g = map { $wire->{methods}{$_} } grep { /\A(?:$sub)\z/ } sort keys $wire->{methods}->%*;
        my %t = map { ( $_ => $_ ) } map { $_->{stamp} // () } grep { $want->($_) } map { $_->{nodes}->@* } @g;
        push @out, join ' or ', map { $_ == $FOO ? 'FOO' : $_ == $BAR ? 'BAR' : $_->name } sort { $a->name cmp $b->name } values %t;
    }
    is( $out[1], $out[0], '(and without C)' );
    return $out[0];
}
my $self = sub ($n) { $n->{op} eq 'LexicalAccess' && ( $n->{fields}{symbol} // '' ) =~ /\A\$?self\z/ };
my $new  = sub ($n) { $n->{op} eq 'Call' && ( $n->{fields}{name} // '' ) eq 'new' };

is( types( 'class Foo { method m { return $self } } print ref Foo->new->m;', 'Foo::m', $self ), 'FOO', '$self' );
is( types( 'class Foo { method m { my $c = sub { $self }; $c->() } } print ref Foo->new->m;', 'Foo::m::__ANON__.*', sub ($n) { $n->{op} eq 'CellRead' } ), 'FOO', '$self in a closure' );
is( types( 'class Foo { } my $o = Foo->new; print ref $o;', 'main::__PROGRAM__', $new ), 'FOO', 'what a class makes' );
is( types( 'class Foo { } class Bar :isa(Foo) { method m { return $self } } my $o = Bar->new; print ref $o->m;', 'main::__PROGRAM__', $new ), 'BAR', 'a subclass' );
is( types( 'class Foo { } class Bar :isa(Foo) { method m { return $self } } print ref Bar->new->m;', 'Bar::m', $self ), 'BAR', '... and its $self' );
is( types( 'class Foo { field $n = 3; field $o; ADJUST { $o = $self } method o { $o } } print ref Foo->new->o;', 'Foo::.*', sub ($n) { $n->{op} eq 'NewObject' } ), 'FOO', 'the object as a constructor makes it' );
ok( $BAR->is_subtype($FOO), 'an object of the subclass is one of the class' );

unlike( types( 'package P; sub new { return 5 } package main; my $o = P->new; print $o;', 'main::__PROGRAM__', $new ), qr/Object/, "a package's new" );
unlike( types( 'package P; sub f { my $self = shift; $self->g; return $self } sub g { 1 } package main; print P->f;', 'P::f', $self ), qr/Object/, 'a variable called $self' );
for ( [ '$self = 5;', 'stored into' ], [ 'my $r = \$self; $$r = 5;', 'stored into by reference' ], [ 'main::h($self);', 'stored into by a sub it is handed to' ],
    [ 'my $h = \&main::h; $h->($self);', '... which is not known by name' ], [ 'my $c = sub { $self = 5 }; $c->();', '... or by a closure' ], [ '$_ = 5 for $self;', '... or by a loop over it' ] ) {
    unlike( types( "sub h { \$_[0] = 5 } class Foo { method m { $_->[0] print \$self; } } Foo->new->m;", 'Foo::m', $self ), qr/FOO/, "one $_->[1]" );
}
unlike( types( 'my $mk = sub { return sub { $_[0] = "abc"; 1 } }; class Foo { method m ($c) { $c->()->($self); print $self } } Foo->new->m($mk);', 'Foo::m', $self ), qr/FOO/, 'one stored into by a closure a closure makes' );

done_testing;
