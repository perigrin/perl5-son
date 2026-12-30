# ABOUTME: `for my $e ( $z, $n ? $x : $y ) { $e .= "a" }` writes $x or $y: each is kept in memory, and read after the loop.
# ABOUTME: a map or a grep whose block writes $_ over such a choice is refused by name, as one over the variable is.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# printed($loop) -> the op that the last print of the program reads $y by, or why there is no graph.
my sub printed ($loop) {
    my $file = "$dir/p.pl";
    open my $out, '>', $file or die $!;
    print $out "use v5.42; no warnings; my ( \$x, \$y, \$z ) = ( 1, 2, 5 ); my \$n = \@ARGV; $loop print \$y;";
    close $out or die $!;
    my $wire  = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $file 2>$dir/err) ) };
    my $nodes = $wire && $wire->{methods}{'main::__PROGRAM__'}{nodes} or do {
        open my $in, '<', "$dir/err" or die $!;
        return join( '', <$in> ) =~ /(GAP: [^`]*)/ ? $1 : 'no graph';
    };
    my %node = map { ( $_->{id} => $_ ) } @$nodes;
    my ($print) = reverse grep { $_->{op} eq 'Print' } @$nodes;
    my $read = $node{ $print->{inputs}[0] };
    $read = $node{ $read->{inputs}[0] } while $read->{op} eq 'Coerce';
    return $read->{op};
}

is printed('for my $e ( $z, $n ? $x : $y ) { $e .= "a" }'),        'LexicalAccess', 'an item beside another';
is printed('for my $e ( $n ? $x : $y ) { $e = 7 }'),               'LexicalAccess', 'the only item';
is printed('for ( $z, $n ? $x : $z ? $y : 4 ) { s/2/u/ }'),        'LexicalAccess', 'a choice in a choice, through $_';
is printed('for my $e ( $z, $n ? ( $x, 4 ) : ( $y, 3 ) ) { $e = 7 }'), 'LexicalAccess', 'a list in each arm';
is printed('for my $e ( $z, $n ? $x : 4 ) { $e = 7 }'),               'Constant',      'one that no arm names keeps its value';
is printed('my @m = map { $_ = 9 } ( $n ? $x : $y );'), 'GAP: a map or grep over a ', 'a map that writes it is refused';

done_testing;
