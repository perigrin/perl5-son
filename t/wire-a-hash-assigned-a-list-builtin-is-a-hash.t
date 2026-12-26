# ABOUTME: `my %inv = reverse %h`: the hash is a hash literal of the call's list, as `my %x = f()`
# ABOUTME: is -- not the list itself, which a consumer reads as no hash ($inv{$k} stopped).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# SEVENTH FINAL AUDIT, tj70 (tj23 too): `my %inv = reverse %h; ... $inv{$_}`,
# a valid program, was stopped by chalk's U18 kind check: the walk bound
# %inv to the `reverse` call itself (a List, the list-builtin shortcut that
# is right for an array) and the element read's container was that list.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>&1) }
sub wire ($src) { my $f = file($src); Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null) ) }

for my $c (
    [ 'reverse', 'my %h = (a => 1, b => 2); my %inv = reverse %h; print join("", map { "$_$inv{$_}" } sort keys %inv), "\n";' ],
    [ 'sort',    'my %x = sort qw(b 2 a 1); print join(",", map { "$_=$x{$_}" } sort keys %x), "\n";' ],
    [ 'grep',    'my @l = (a => 1, b => 2); my %x = grep { 1 } @l; print $x{b}, "\n";' ],
) {
    my ( $name, $src ) = @$c;
    my @n   = wire($src)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by  = map { $_->{id} => $_ } @n;
    my @hel = grep { $_->{op} eq 'Subscript' && ( $_->{fields}{kind} // '' ) eq 'hash' } @n;
    ok scalar(@hel), "$name: an element read of the hash";
    is [ map { $by{ $_->{inputs}[0] }{op} } @hel ], [ map { 'HashLiteral' } @hel ], "$name: its container is a hash literal, not the call";
    my $out = SoN::Deparse->new->render( wire($src) );
    is run_perl($out), run_perl($src), "$name: the round trip is perl's answer";
}

done_testing;
