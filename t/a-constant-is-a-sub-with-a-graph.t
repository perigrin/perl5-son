# ABOUTME: perl keeps a `use constant` as a bare value with no code. It is a sub of its package all
# ABOUTME: the same: it has a record and a graph. So is an imported sub, whose graph is the one it has at home.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Wire ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

sub wire_of ($src) {
    my $file = "$dir/m.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} $src;
    close $fh or die "close $file: $!";
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $file 2>/dev/null);
    return length $wire ? Sereal::Decoder->new->decode($wire) : {};
}

my $wire = wire_of(<<'P');
use v5.42;
package F {
    use constant ONE => 3;
    use constant { HALF => 0.5, TEXT => "a\$b\x{263a}\n" };
    use constant LIST => ( 5, 9 );
    use constant NONE => ();
    use constant GONE => undef;
    use constant NO   => !!0;
    use constant BIG  => 9**9**9;
    use constant REF  => [1];
    sub new { bless {}, shift }
}
say F->can('ONE') ? 1 : 0;
P

my $subs = $wire->{classes}{F}{subs} // {};
is( [ sort keys %$subs ], [qw(BIG GONE HALF LIST NO NONE ONE TEXT new)], 'each constant is a sub of its package, one of a reference aside' );
is( $subs->{ONE}{signature}{kind}, 'implicit', 'perl does not check what a constant is called with' );

# constants($name): the constants in the graph of that sub, in order.
sub constants ($name) {
    return [ map { $_->{fields}{value} } grep { $_->{op} eq 'Constant' } ( $wire->{methods}{"F::$name"} // {} )->{nodes}->@* ];
}
is( constants('ONE'),  ['3'],              'a whole number' );
is( constants('HALF'), ['0.5'],            'a fraction' );
is( constants('TEXT'), ["a\$b\x{263a}\n"], 'text' );
my $list = constants('LIST');
is( [ sort $list->@* ], [ 5, 9 ], 'each of a list' );

# The package that imports a sub names it among its own, by the name it has there.
{
    my $w = wire_of(q{package Low { sub floor { int $_[0] } sub low { 1 } }
        package F { BEGIN { *floor = \&Low::floor; *under = \&Low::low } sub new { bless {}, shift } }
        package Kid { BEGIN { our @ISA = ('Low') } sub own { 1 } } BEGIN { Kid->low }
        print F->new->floor;});
    my $of = $w->{classes}{F}{subs};
    is( { map { $_ => $of->{$_}{graph} } keys %$of }, { floor => 'Low::floor', under => 'Low::low', new => 'F::new' }, 'an import has the graph of the sub it is' );
    is( $of->{under}{name}, 'under', '... and the name it was given' );
    is( [ keys $w->{classes}{Kid}{subs}->%* ], ['own'], 'a method perl found in a parent is no import' );
}

is( [ keys wire_of(q{package Only { use constant fl => 3 } print Only->fl;})->{classes}{Only}{subs}->%* ], ['fl'], 'a package of nothing but a constant' );

is( [ sort keys wire_of('sub f { 1 } print f();')->{methods}->%* ], [qw(main::__PROGRAM__ main::f)], 'none of perl\'s own, or of the toolchain\'s' );

done_testing;
