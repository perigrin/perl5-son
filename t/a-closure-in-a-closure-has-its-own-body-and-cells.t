# ABOUTME: A closure inside a closure: named after the one it is in (two on one line are two bodies), and handed that
# ABOUTME: one's cells on. A closure over a file's variable, in a sub: its cell names the variable (`file`).
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::MOP::Type ();

sub wire ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; $src\n"; close $fh;
    return Sereal::Decoder->new->decode( scalar qx($^X @{[ map { "-I$_" } @INC ]} -MO=-q,SoN,sereal $pl 2>/dev/null) );
}
sub nodes ( $w, $sub ) { return ( $w->{methods}{$sub}{nodes} // [] )->@* }

{
    my $w = wire('sub f { my $i = sub { my $j = sub { "a" }; $j->() }; $i->() } sub g { my $i = sub { my $j = sub { "b" }; $j->() }; $i->() } print f(), g();');
    my %says = map { my $s = $_; ( $s => join ',', map { $_->{fields}{value} // '' } grep { $_->{op} eq 'Constant' } nodes( $w, $s ) ) } grep { /__ANON__.*__ANON__/ } keys $w->{methods}->%*;
    is_deeply [ sort values %says ], [qw(a b)], 'two inner closures at one place of two others: two bodies';
    is scalar( grep { /\Amain::f::__ANON__/ } keys %says ), 1, 'each named after the closure it is in';
}
{
    my $w = wire('sub f ($t) { my $i = sub { my $j = sub { ++$t }; $j->() + $j->() }; $i->() } print f(1);');
    my ($mid) = grep { /\Amain::f::__ANON__:\d+:\d+\z/ } keys $w->{methods}->%*;
    my %n = map { $_->{id} => $_ } nodes( $w, $mid );
    my ($anon) = grep { $_->{op} eq 'AnonSub' } values %n;
    ok $anon, 'the inner closure is there to be called' or diag explain [ keys $w->{methods}->%* ];
    is $anon && $n{ $anon->{inputs}[0] }{op}, 'CellParam', 'over the cell the middle one was handed';
}
{
    my $w = wire('my $t = 1; my @l; sub f ($x) { my $g = sub ($k) { $t += $k; push @l, $k }; $g->($x) } f(2); print $t, @l;');
    my %n = map { $_->{id} => $_ } nodes( $w, 'main::f' );
    is_deeply [ sort map { my $v = $n{ $_->{inputs}[0] }; ( $v->{fields}{sigil} // '?' ) . ( $v->{fields}{symbol} // $v->{op} ) . ( $v->{fields}{file} ? ' file' : '' ) } grep { $_->{op} eq 'MakeCell' } values %n ],
        [ '$t file', '@l file' ], q{a sub's closure over the file's variables names them};
}
done_testing;
