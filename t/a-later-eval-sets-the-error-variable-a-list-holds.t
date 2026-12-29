# ABOUTME: `$@` handed on by ||, // , && or ?: in a list is read when the list is used: a later eval, or a
# ABOUTME: call that may run one, has set it by then. It is read there, or refused by name.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err";
    return ( $wire, do { local $/; <$e> } );
}
# the memory versions the program's nodes that say `$@` read it at
sub versions ($src) {
    my ( $wire, $err ) = compile($src);
    return $err unless length $wire;
    my %at = map { ( $_->{mem_in} // 'none' ) => 1 }
        grep { $_->{op} eq 'EntryDef' && $_->{fields}{symbol} eq '@' && $_->{fields}{sigil} eq '$' }
        Sereal::Decoder->new->decode($wire)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    return scalar keys %at;
}
my $F = 'sub f { eval { die "x\n" }; 1 } eval { die "q\n" }; ';
my $G = 'sub f { 1 } eval { die "q\n" }; ';
for my $use ( 'print $@ || 1, f();', 'my @l = map { $_ } ($@ // 3, f()); print "@l";', 'sub w { print $_[0] } w($@ || 1, f());' ) {
    is versions( $F . $use ), versions( $G . $use ) + 1, "read again after the call that runs an eval: $use";
}
like( ( compile( $F . 'my @k = (1); print @k ? $@ : 1, f();' ) )[1], qr/GAP: an SV operand handed on by \?:/, 'a ?: is refused' );
ok length( ( compile( $G . 'my @k = (1); print @k ? $@ : 1, f();' ) )[0] ), 'but not where no eval comes';
done_testing;
