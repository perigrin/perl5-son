# ABOUTME: SoN::Promote reads a promoted argument where perl pushed it only where no store
# ABOUTME: between that and the call may store it: a store by name after a `local` stores the scalar read after it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use lib 'lib';

# THE DEFECT (sixth final audit, U17: probes u/ud590, u/uo25):
# `our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x = 9)` printed two undefs
# for perl's `9 9`. Both arguments were promoted to reads at the `local`'s
# version; AliasProof::effects took `$x = 9` for a store of no scalar a read
# could see, as it is for a read made BEFORE the `local` (the old scalar).
# A read after the `local` reads the new scalar, which the store stores.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null) );
}
# args($w) -> (the call of main::f, the nodes it is handed)
sub args ($w) {
    my @n = $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my ($c) = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'main::f' } @n;
    my %by = map { ( $_->{id} => $_ ) } @n;
    return ( $c, map { $by{$_} } $c->{inputs}->@* );
}

for my $src (
    'our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x = 9), "\n";',
    'our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x = 9), "$x\n";',
) {
    my ( $c, @a ) = args( wire($src) );
    for my $i ( 0 .. $#a ) {
        my $a = $a[$i];
        ok( $a->{fields}{place} || !$a->{fields}{promoted} || $a->{mem_in} == $c->{mem_in},
            "argument $i is read where the call reads it, after the store: $src" )
            or diag "mem_in $a->{mem_in}, the call's $c->{mem_in}";
    }
}
# V14, BY ITS OWN RULE (it shares nothing with the pass's proof): the same
# wire with both arguments promoted by hand at the `local`'s version, and
# SoN::AliasProof answering "private" to everything, is rejected.
{   require SoN::Verify;
    my $w = wire('our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x = 9), "\n";');
    my ( $c, @a ) = args($w);
    my ($l) = grep { $_->{op} eq 'EntryWrite' && $_->{fields}{local} } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    for my $a (@a) { delete $a->{fields}{place}; $a->{mem_in} = $l->{id}; $a->{fields}{promoted} = !!1 }
    no warnings 'redefine';
    local *SoN::AliasProof::conflict       = sub { 0 };
    local *SoN::AliasProof::arg_private    = sub { undef };
    local *SoN::AliasProof::stored_between = sub { undef };
    local *SoN::AliasProof::args_escape    = sub { 0 };
    my @v = grep { $_->{rule} eq 'promoted-not-private' } SoN::Verify::verify($w)->{violations}->@*;
    ok( scalar @v, 'V14 rejects a promoted read at a `local`\'s version with a store by the name before the call' );
}
done_testing;
