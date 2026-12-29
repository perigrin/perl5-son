# ABOUTME: `sub { $x = [] }` writes the variable it captured, as `$x = [1]` does: perl makes both one op that
# ABOUTME: stores into the variable itself (emptyavhv), and the closure's own pad slot is not that variable.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# writes($body) -> the ops of the stores in the closure `sub { $body }` over a `my $x`.
my sub writes ($body) {
    my $file = "$dir/p.pl";
    open my $out, '>', $file or die $!;
    print $out "use v5.42; my \$x = 1; my \$f = sub { $body }; \$f->(); print ref \$x;";
    close $out;
    my $wire = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $file 2>$dir/err) ) } or return 'no graph';
    my ($name) = grep { /__ANON__/ } keys $wire->{methods}->%* or return 'no closure';
    return join ' ', grep { /\A(?:Assign|CellWrite)\z/ } map { $_->{op} } $wire->{methods}{$name}{nodes}->@*;
}
is writes('$x = [1]'),              'CellWrite', 'an array with something in it';
is writes('$x = []'),               'CellWrite', 'an empty one';
is writes('$x = {}'),               'CellWrite', 'an empty hash';
is writes('my $y = []; $x = $y;'),  'CellWrite', 'an empty one by way of a my of its own';

done_testing;
