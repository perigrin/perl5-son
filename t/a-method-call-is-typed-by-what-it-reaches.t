# ABOUTME: A call's type is the union of what every sub it can reach gives in that call's context; where
# ABOUTME: one of them is not known it is that context's own: Scalar, List or Void. Never Unknown.
use v5.42;
use Test::More;
use File::Temp ();
use Sereal::Decoder ();
use SoN::MOP::Type ();

# call_type($classes, $call, $name) -> the type of the program's one call of $name, C's and perl's the same.
sub call_type ( $program, $name ) {
    my $f = File::Temp->new( SUFFIX => '.pl' );
    print $f "use v5.42; use experimental 'class';\n$program\n";
    close $f;
    my @got;
    for my $pp ( 0, 1 ) {
        local $ENV{SON_PP} = $pp;
        my $wire = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $f 2>/dev/null) ) } or return "no wire: $program";
        my @c = grep { $_->{op} eq 'Call' && $_->{fields}{dispatch_kind} ne 'builtin' && ( $_->{fields}{name} // '' ) eq $name }
            map { $_->{nodes}->@* } grep { defined } $wire->{methods}->@{qw(main::__PROGRAM__ main::f)};
        push @got, join ' ', map { $_->{stamp} ? $_->{stamp}->name : 'none' } @c;
    }
    is( $got[1], $got[0], '(and without C)' );
    return $got[0];
}
my ( $SCALAR, $LIST, $VOID ) = ( 'my $r = $x->m; return $r', 'my @r = $x->m; return scalar @r', '$x->m; return 1' );
for my $row (
    [ 'return 1',                 'return 2',              $SCALAR, 'Int',                 'two that give an integer' ],
    [ 'return 1',                 'return "x"',            $SCALAR, 'Str',                 'an integer or a string' ],
    [ 'return 1',                 'return',                $SCALAR, 'Maybe[Int]',          'a bare return' ],
    [ 'return 1',                 'return',                $LIST,   'List',                '... to a list' ],
    [ 'return 1',                 'return 2',              $LIST,   'Int',                 'one value to a list' ],
    [ 'my @a = (1, 2); return @a', 'return 2',             $SCALAR, 'Int',                 'an array: its count' ],
    [ 'my @a = (1, 2); return @a', 'return 2',             $LIST,   'List',                '... to a list' ],
    [ 'return (1, "x")',          'return "y"',            $SCALAR, 'Str',                 'a list: its last' ],
    [ 'return $self',             'return $self',          $SCALAR, 'Object[C]|Object[D]', 'the object' ],
    [ 'die "no"',                 'return 1',              $SCALAR, 'Int',                 'one that always dies gives nothing' ],
    [ 'return $self->k',          'return 1',              $SCALAR, 'Int',                 'one that gives what another does' ],
    [ 'die "a" if $x; return 1',  'return 1',              $SCALAR, 'Int',                 'a way that dies gives nothing' ],
    [ 'return $_[0]',             'return 1',              $SCALAR, 'Scalar',              'a value of no known type' ],
    [ 'return $_[0]',             'return 1',              $LIST,   'Scalar',                '... to a list: one of them' ],
    [ 'my ($s, $y) = @_; return $y', 'return 1', $SCALAR, 'Scalar', 'a value with no type' ],
    [ 'my ($s, $y) = @_; return $y', 'return 1', $LIST, 'List', '... to a list' ],
    [ 'my $s = "abc"; return $s =~ /(b)(c)/', 'return 1',   $LIST,   'List',                "a match's captures, to a list" ],
    [ 'my $s = "abc"; return $self && $s =~ /(b)(c)/', 'return 1', $LIST, 'List',          '... behind an &&' ],
    [ 'return eval { die "x" }',  'return 1',              $LIST,   'List',                'an eval that may give none, to a list' ],
    [ 'return caller',            'return 1',              $LIST,   'List',                "a builtin's, to a list" ],
    [ 'return 1',                 'return 2',              $VOID,   'Void',                'a call for its effect' ],
    [ 'die "no"',                 'die "nor"',             $VOID,   'None',                '... that always dies' ],
    [ 'die "no"',                 'die "nor"',             $SCALAR, 'None',                'both always die' ],
  )
{
    my ( $c, $d, $call, $want, $why ) = @$row;
    my ( $C, $DD ) = map { /\@_|\$_\[/ ? "sub m { $_ }" : /\$x/ ? "method m (\$x = 0) { $_ }" : "method m { $_ }" } $c, $d;
    is( call_type( "class C { method k { 7 } $C } class D { $DD } sub f (\$x) { $call } print f(\$_) for C->new, D->new;", 'm' ), $want, $why );
}
my $new = q{class A { method m { 1 } } class C { method m { "cc" } }};
is( call_type( "$new { no warnings; *A::new = sub { return C->new } } my \$x = A->new; print \$x->m;", 'm' ), 'Str', "an object from a class's new made anew: every m's" );
is( call_type( "$new my \$x = A->new; print \$x->m;", 'm' ), 'Int', "... and from its own" );
is( call_type( 'class A { method m { 1 } } my %h = (a => A->new); print $h{a}->m;', 'm' ), 'Int', 'an object in a hash' );
is( call_type( 'class A { method m { 1 } } my @l = (A->new, A->new); print $l[1]->m;', 'm' ), 'Int', '... in an array' );
is( call_type( 'class A { method m { 1 } } my $l = [ A->new, 2 ]; print $l->[0]->m;', 'm' ), 'Int', '... beside an integer' );
my $can = q{sub f ($x) { my $r = $x->can("m"); return $r } print f(C->new);};
is( call_type( "class C { method m { 1 } } $can", 'can' ), 'Maybe[CodeRef]', "perl's can" );
is( call_type( "class C { method can (\$n) { \$n } } $can", 'can' ), 'Scalar', "... where a class has its own" );
is( call_type( 'sub f ($x) { my $r = $x->isa("C"); return $r } print f("C");', 'isa' ), 'Boolean', "perl's isa" );
is( call_type( 'sub f ($c) { my $r = $c->(1); return $r } print f(sub { 1 });', '' ), 'Scalar', 'a code value' );
is( call_type( 'sub g { return $_[0] * 2 } my $c = \&g; print $c->(21);', '' ), 'Num', '... of one known sub' );
is( call_type( 'sub g { return $_[0] * 2 } my $c = \&g; { no warnings; *g = sub { "x" } } print $c->(21);', '' ), 'List', '... that may be replaced' );
is( call_type( 'sub g { return $_[0] } sub f ($c) { my $r = g($c); return $r } print f(1);', 'main::g' ), 'Scalar', 'a sub by its name' );
is( call_type( 'sub g { my @a = @_; return @a } sub f ($c) { my $r = g($c); return $r } print f(1);', 'main::g' ), 'Int', '... its count' );
is( call_type( 'sub f ($x, $m) { my $r = $x->$m; return $r } class C { method m { 1 } } print f(C->new, "m");', '' ), 'Scalar', 'a method by a name made at run time' );

done_testing;
