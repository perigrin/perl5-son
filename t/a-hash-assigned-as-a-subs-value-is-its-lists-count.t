# ABOUTME: A sub that ends in `my %h = LIST` gives a scalar caller how many items LIST had (4 for (a => 1, a => 2)),
# ABOUTME: not the hash's size: the Return's scalar reading says so, by a return, an arm or an anonymous sub too.
use v5.42;
use Test::More;
use File::Temp qw(tempfile);
use lib 'lib';
use SoN::Wire;
use SoN::MOP::Type;
use Sereal::Decoder;

my $INC = join ' ', map { "-I$_" } @INC;

# ran($src) -> [ what perl prints, f's Return, the wire ]
sub ran ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "no warnings;\n$src\n";
    close $fh;
    my $perl = qx($^X $pl 2>&1);
    my $wire = Sereal::Decoder->new->decode( scalar qx($^X $INC -MO=-q,SoN,sereal $pl 2>/dev/null) );
    my ($ret) = map { grep { $_->{op} eq 'Return' } $_->{nodes}->@* } grep { $_ } ( SoN::Wire::by_name($wire)->{methods} // {} )->@{ 'main::f', 'main::__ANON__' };
    return [ $perl, $ret, $wire ];
}

# faces($src) -> how many readings f's Return has
sub faces ($src) { my $r = ran($src)->[1]; return $r ? scalar $r->{inputs}->@* : 'no graph' }

is faces('sub f { my %h = @_ } my $s = f(1, 2, 1, 3); print $s;'), 2, 'its last statement';
is faces('sub f { return my %h = @_ } my $s = f(1, 2, 1, 3); print $s;'), 2, 'its return';
is faces('sub f { if ( $_[0] ) { my %h = @_ } else { 7 } } my $s = f(1, 2, 1, 3); print $s;'), 2, 'an arm of it';
is faces('sub f { my %h = @_; %h } my $s = f(1, 2, 1, 3); print $s;'), 1, 'the hash itself is the hash: one reading, as before';

# (and the count is of the list: a number here, never the hash's size)
for my $body ( 'my %h = ( a => 1, a => 2 )', 'return my %h = ( a => 1, a => 2 )' ) {
    my $r = ran("sub f { $body } my \$s = f(); print \$s;");
    my ($g) = SoN::Wire::by_name( $r->[2] )->{methods}{'main::f'};
    my %by  = map { ( $_->{id} => $_ ) } $g->{nodes}->@*;
    my $s   = $by{ $r->[1]{inputs}[1] // -1 } // {};
    $s = $by{ $s->{inputs}[0] } while ( $s->{op} // '' ) eq 'Coerce';
    is( ( $s->{fields} // {} )->{value}, 4, "$body: four items" );
    is $r->[0], 4, 'as perl says';
}
done_testing;
