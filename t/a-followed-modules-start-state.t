# ABOUTME: A followed module's file-level code is a BEGIN block of the wire, before the import of the `use`
# ABOUTME: that loaded it: its package variables are stored by that code, an object's bless among it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# THE DEFECT (second final audit, class K9): `use ZUp; print "$ZUp::n"` --
# the module says `our $n = 1` -- printed an empty line. perl runs a used
# module's file at compile time and frees its code; the wire held the
# module's subs and nothing of the state its file left.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ( $src, $err = '2>&1' ) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o "use lib 't/lib'; $src";
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal $f $err);
}
# the program's BEGIN blocks, each the stores it makes into K9's packages
# (`name=constant`, or the op of the value) and the calls it makes, in order
sub blocks ($json) {
    my $w = Sereal::Decoder->new->decode($json);
    return [ map { my @n = $_->{nodes}->@*; my %by = map { $_->{id} => $_ } @n;
        [ map { my $n = $_; my ( $t, $v ) = map { $by{ $_ // -1 } } ( $n->{inputs} // [] )->@[ 0, 1 ];
                $n->{op} eq 'Call' ? $n->{fields}{name}
                : $n->{op} eq 'EntryWrite' ? "$t->{fields}{package}::$t->{fields}{symbol}=" . ( $v->{fields}{value} // $v->{op} ) : () } @n ]
    } grep { $_->{phase} eq 'BEGIN' } ( $w->{phase_blocks} // [] )->@* ];
}
my $use = [ 'require', 'import' ];    # `use lib`, and the module's `use`
my $mod = bag { item 'K9::Mod::n=1'; item 'K9::Mod::s=a"b'; item 'K9::Mod::l=ArrayLiteral'; item 'K9::Mod::r=ArrayLiteral'; item 'K9::Mod::h=HashLiteral'; end() };

for my $src ( 'use K9::Mod; print "$K9::Mod::n $K9::Mod::s\n";', 'use K9::Mod; K9::Mod::bump(); print K9::Mod::get(), "\n";' ) {
    is blocks( compile( $src, '2>/dev/null' ) ), [ $use, $mod, $use ], "the file's stores, before its import: $src";
}
unlike compile('use K9::Mod; print "@K9::Mod::l $K9::Mod::r->[0] @{ $K9::Mod::h{k} }\n";'), qr/GAP/, 'arrays, hashes and references of plain values: lowered';
unlike compile('use K9::ModObj; print ref($K9::ModObj::o), "\n";'), qr/GAP/, 'an object: not refused';
is blocks( compile( 'use K9::ModObj; print ref($K9::ModObj::o), "\n";', '2>/dev/null' ) ), [ $use, [ 'bless', 'K9::ModObj::o=Call' ], $use ], '... its bless is run';
is blocks( compile( 'use K9::Mod; BEGIN { $K9::Mod::n = 5 } print "$K9::Mod::n\n";', '2>/dev/null' ) ), [ $use, $mod, $use, ['K9::Mod::n=5'] ],
    'a BEGIN block that writes one: after the file';
is blocks( compile( 'use K9::Mod; BEGIN { $main::c = $K9::Mod::n } print "$main::c\n";', '2>/dev/null' ) ), [ $use, $mod, $use, ['main::c=EntryDef'] ],
    'a BEGIN block that reads one: after the file, a read of it';
unlike compile('use K9::Mod; print defined $K9::Mod::u ? "d" : "u", "\n";'), qr/GAP/, 'an undef one: nothing to say';
done_testing;
