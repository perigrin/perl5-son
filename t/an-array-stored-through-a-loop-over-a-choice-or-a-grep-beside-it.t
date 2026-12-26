# ABOUTME: A `my` array a loop stores through its alias, where the loop's list holds it beside a grep or map, or as one
# ABOUTME: way of a choice with one (`w($_) for ( grep {...} @y ), @l`): a later `"@l"` reads it, and is not `@l` as made.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# joined($src) -> the operation of what f's `"@l"` joins: a read of the array, or the constant it was made of
sub joined ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    my $w = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err) ) }
        or return do { open my $e, '<', "$dir/err"; join '', <$e> };
    my %n = map { ( $_->{id} => $_ ) } $w->{methods}{'main::f'}{nodes}->@*;
    my ($join) = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'join' } values %n;
    return $n{ $join->{inputs}[1] }{op};
}
for my $c (
    [ 'beside a grep, to a call',     'w($_) for ( grep { $_ ne "x" } @y ), @l;' ],
    [ 'a named variable, to a call',  'for my $e ( ( grep { $_ ne "x" } @y ), @l ) { w($e) }' ],
    [ 'a named variable, stored',     'for my $e ( ( grep { $_ ne "x" } @y ), @l ) { $e .= "w" }' ],
    [ 'a choice with a grep',         'w($_) for $c ? ( grep { $_ ne "x" } @y ) : @l;' ],
    [ 'a choice with a map, a store', '$_ .= "w" for $c ? ( map { $_ } @y ) : @l;' ],
    [ 'a choice, a callee\'s $_',     'u() for $c ? ( map { $_ } @y ) : @l;' ],
    [ 'a loop that stores nothing',   'my $n = 0; for my $e ( ( grep { $_ ne "x" } @y ), @l ) { $n++ }', 'Constant' ],
) {
    my ( $name, $loop, $want ) = @$c;
    is joined("use v5.42; sub w { \$_[0] .= 'w' } sub u { \$_ .= 'w' } sub f (\@y) { my \$c = \@y > 2; my \@l = (5); $loop \"\@l\" } print f(1);"),
        $want // 'PostfixDeref', $name;
}

done_testing;
