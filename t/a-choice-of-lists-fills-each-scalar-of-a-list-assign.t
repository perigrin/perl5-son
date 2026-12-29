# ABOUTME: `my ( $n, $o ) = $c ? @list : ($one)`: an arm that is one op but gives many values, an array or a
# ABOUTME: call, fills every target; and an arm of one value leaves the rest undef.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# choice($assign) -> the arms' kinds of the value a list assign of sub f takes, or why there is no graph.
my sub choice ($assign) {
    my $file = "$dir/p.pl";
    open my $out, '>', $file or die $!;
    print $out "use v5.42; no warnings; sub two { return (8, 9) } sub f (\$m) { $assign; return \$n . \$o } print f(1), f( [ 1, 2 ] );";
    close $out;
    my $wire  = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $file 2>$dir/err) ) };
    my $nodes = $wire && $wire->{methods}{'main::f'} && $wire->{methods}{'main::f'}{nodes} or return 'no graph';
    my %op    = map { ( $_->{id} => $_ ) } @$nodes;
    my ($store) = grep { $_->{op} eq 'Assign' && ( $_->{fields}{targets} // 0 ) == 2 } @$nodes or return 'no list assign';
    my $of   = $op{ $store->{inputs}[-1] };
    my @arms = $of->{inputs}->@*;
    shift @arms if $of->{op} eq 'TernaryExpr';
    return join ' ', $of->{op}, map { $op{$_}{op} } @arms;
}
is choice('my ( $n, $o ) = ref $m ? $m->@* : ($m)'),       'TernaryExpr ArrayLiteral ArrayLiteral', 'an array, or one value';
is choice('my ( $n, $o ) = ref $m ? 5 : $m->@*'),          'TernaryExpr ArrayLiteral ArrayLiteral', 'the other way round';
is choice('my ( $n, $o ) = ref $m ? two() : $m'),          'Phi ArrayLiteral ArrayLiteral',         'a call, or one value';
is choice('my ( $n, $o ); ( $n, $o ) = ref $m ? two() : $m'), 'Phi ArrayLiteral ArrayLiteral',      'into scalars that were there';
is choice('my ( $n, $o ) = ( 7, ref $m ? $m->@* : $m )'),  choice('my ( $n, $o ) = ( 7, ref $m ? $m->@* : ( $m, 5 ) )'),
    'one among other items is as one whose arms are written out';
unlike choice('my ( $n, $o ) = ref $m ? 4 : 5'), qr/ArrayLiteral/, 'two single values need no list';

done_testing;
