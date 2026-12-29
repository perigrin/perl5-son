# ABOUTME: `for my $e (@c) { my $v; if (...) { $v = 5 } else { ...; $v = 9 } $e = $v }` stores in the element:
# ABOUTME: $v's merge is a value to store; only the alias's own merge was stored already, in each arm.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# stores($body) -> how many element stores the program `for my $e (@c) { $body }` makes, or why there is no graph.
my sub stores ( $body, $around = '%s' ) {
    my $file = "$dir/p.pl";
    open my $out, '>', $file or die $!;
    print $out 'use v5.42; no warnings; my @c = ( 1, 2, 1 ); my $n = @ARGV; ', sprintf( $around, "for my \$e (\@c) { $body }" ), ' print "@c";';
    close $out;
    my $wire  = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $file 2>$dir/err) ) };
    my $nodes = $wire && $wire->{methods}{'main::__PROGRAM__'}{nodes} or return 'no graph';
    my %op    = map { ( $_->{id} => $_->{op} ) } @$nodes;
    return scalar grep { $_->{op} eq 'Assign' && $op{ $_->{inputs}[0] } eq 'Subscript' } @$nodes;
}
my $if = 'my $v; if ( $n ) { $v = 5 } else { print "x"; $v = 9 }';
is stores("$if \$e = \$v;"),                                  1, 'a value merged after an if';
is stores('$e = do { if ($n) { print "y"; 5 } else { 9 } };'), 1, 'the value of a do block';
is stores('$e = $n ? do { print "y"; 5 } : 9;'),              1, 'a choice with an effect in an arm';
is stores( '$e = $v', "for my \$t (1) { $if %s }" ),          1, 'in an outer loop, merged there';
is stores('if ($n) { print "y"; $e = 5 } else { $e = 9 }'),   2, "the alias's own merge is not stored again";
is stores('for my $k ( 1, 2 ) { if ( $k == $n ) { $e = 5; last } }'), 1, "nor its value at an inner loop's exit";

done_testing;
