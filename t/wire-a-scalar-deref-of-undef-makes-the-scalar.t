# ABOUTME: `$$n` of an undef `my $n` where perl makes the scalar (a call's argument,
# ABOUTME: `defined $$n`, `\$$n`) stores a Ref[anon] into $n and derefs it (audit 8 R2).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!; print $o $src; close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!; my $err = do { local $/; <$e> };
    return ( length $json ? Sereal::Decoder->new->decode($json) : undef, $err );
}

for my $src (
    q{use strict; sub f { } my $n = undef; f($$n); print ref($n), "\n";},
    q{use strict; my $n; my $c = defined $$n; print ref($n), "\n";},
    q{use strict; my $n = undef; my $c = \$$n; print ref($n), "\n";},
) {
    my ( $w, $err ) = wire($src);
    unlike $err, qr/GAP/, "not refused: $src";
    my @n = ( $w->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    my ($anon) = grep { $_->{op} eq 'Ref' && ( $_->{fields} // {} )->{anon} } @n;
    ok $anon, "a Ref[anon]: $src" or next;
    my %by = map { $_->{id} => $_ } @n;
    my $deref = grep { $_->{op} eq 'PostfixDeref' && $_->{inputs}[0] eq $anon->{id} } @n;
    ok $deref, '... dereferenced';
    my $rt = grep { $_->{op} eq 'RefType' && $_->{inputs}[0] eq $anon->{id} } @n;
    ok $rt, '... and $n is it after';
}
# A read only (no MOD): perl does not make it -- no Ref[anon].
{
    my ( $w ) = wire(q{no strict; my $n; my $c = $$n; print defined $n ? "d" : "u", "\n";});
    my @n = ( $w->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    ok !( grep { $_->{op} eq 'Ref' && ( $_->{fields} // {} )->{anon} } @n ), 'an rvalue read makes nothing';
}

done_testing;
