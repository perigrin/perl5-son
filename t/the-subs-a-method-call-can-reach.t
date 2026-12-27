# ABOUTME: The subs a method call can reach: every sub of its name where nothing says what the receiver
# ABOUTME: is, those of its class and the classes below it where a type does; unknown when more may exist.
use v5.42;
use Test::More;
require "./t/lib/Reaches.pl";

my $AB = 'class A { method m { 1 } } class D :isa(A) { method m { 2 } } class C { method m { 3 } } ';

reaches( "$AB sub f (\$x) { return \$x->m } print f(A->new);", 'm: A::m C::m D::m', 'a receiver of no known class: every sub of the name' );
reaches( "$AB my \$x = A->new; print \$x->m;", 'm: A::m D::m', 'an object of A: its own, and an override below it' );
reaches( "$AB my \$x = C->new; print \$x->m;", 'm: C::m', '... and no other class' );
reaches( 'class A { method m { 1 } } class D :isa(A) { } my $x = D->new; print $x->m;', 'm: A::m', 'an inherited one' );
reaches( 'class A { method m { 1 } } class D :isa(A) { method m { return $self->SUPER::m } } print D->new->m;', 'D::SUPER::m: A::m', 'SUPER' );
reaches( 'class A { method m { 1 } } class D :isa(A) { method m { 2 } } my $x = D->new; print $x->A::m;', 'A::m: A::m', 'a method named with its class' );
reaches( 'package P; sub new { return bless {} } sub m { 1 } package Q; sub m { 2 } package main; print P->m;', 'm: P::m', 'a class by its name: that one alone' );
reaches( 'package P; sub m { 1 } package main; sub f ($x) { return $x->m } print f("P");', 'm: P::m', 'a package has its subs' );
reaches( 'class A { method m { 1 } } sub f ($x) { return $x->nope } print f(A->new);', 'nope:', 'a name no sub has' );

for my $row (
    [ 'my $n = "m"; no strict "refs"; *{"A::$n"} = sub { 3 };', 'a glob of a name worked out' ],
    [ '*A::m = sub { 3 };',                                      'a glob of that name' ],
    [ 'my $c = sub { *A::m = sub { 3 } }; $c->();',              '... in a closure' ],
    [ 'eval $ARGV[0];',                                          'an eval of code not known here' ],
    [ 'eval "package A2; sub m { 4 } 1";',                       'an eval that makes a sub' ],
    [ 'require $ARGV[0];',                                       'a file loaded as it runs' ],
    [ 'package Z { our $AUTOLOAD; sub AUTOLOAD { 5 } }',         'an AUTOLOAD' ],
    [ 'package K { use constant m => 5; }',                      'a constant of the name' ],
  )
{
    reaches( "class A { method m { 1 } } $row->[0] sub f (\$x) { return \$x->m } print f(A->new);", 'm: unknown', $row->[1] );
}
reaches( 'class A { method m { 1 } } *A::k = sub { 3 }; sub f ($x) { return $x->m } print f(A->new);', 'm: A::m', "a glob of another name" );
reaches( 'class A { method m { 1 } } eval "1 + 1"; sub f ($x) { return $x->m } print f(A->new);', 'm: A::m', 'an eval that makes none' );
reaches( 'use version; class A { method numify { 1 } } sub f ($x) { return $x->numify } print f(A->new);', 'numify: unknown', "a class of perl's own has one" );
reaches( 'class A { method print { 1 } } sub f ($x) { return $x->print } print f(A->new);', 'print: unknown', 'a file handle has one' );
reaches( 'class A { method print { 1 } } my $x = A->new; print $x->print;', 'print: A::print', '... which an object of A is not' );
reaches( 'class A { method inputs { 1 } } sub f ($x) { return $x->inputs } print f(A->new);', 'inputs: A::inputs', "B::SoN's own classes are not the program's" );
reaches( 'class A { } sub f ($x) { return $x->can("m") } print f(A->new);', 'can: unknown', "perl's own can" );

done_testing;
