# ABOUTME: `\substr($a[1], ...)` is into the element: a store through it is the array's, the hash's or the
# ABOUTME: foreach element's. One store round-trips; a reference used again is refused by the deparser by name.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
sub file_of ($src) { open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh; return "$dir/p.pl" }
sub produce ($src) {
    my $f = file_of($src);
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    return ( Sereal::Decoder->new->decode( $j || '{}' ), do { local $/; <$e> } =~ s/^\S+ syntax OK\n//mr );
}
for my $src (
    'my $x = "abcd"; my $r = \substr($x, 1, 1); $$r = "ZZ"; print "$x\n";',
    'my @a = ("ab", "cd"); my $r = \substr($a[1], 0, 1); $$r = "Q"; print "@a\n";',
    'my %h = (k => "xy"); my $r = \substr($h{k}, 1); $$r = "ZZ"; print "$h{k}\n";',
    'my $p = [ "ab", "cd" ]; my $r = \substr($p->[1], 0, 1); $$r = "Q"; print "@$p\n";',
    'my @a = (1, 2); my $r; for my $x (@a) { $r = \substr($x, 0, 1) } $$r = 5; print "@a\n";',
) {
    my $want = do { my $f = file_of($src); scalar qx($^X $f 2>/dev/null) };
    my ( $w, $err ) = produce($src);
    is $err, '', "nothing refused: $src" or next;
    is [ map { "$_->{rule}: $_->{detail}" } SoN::Verify::verify($w)->{violations}->@* ], [], '... verifies';
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w);
    is defined $out ? do { my $f = file_of($out); scalar qx($^X $f 2>/dev/null) } : 'GAP: ' . $d->gap, $want, '... as perl' or diag $out // '';
}
{
    my ($w) = produce('my $x = "abcd"; my $s = \substr($x, 1, 1); $$s = "ZZ"; $x .= "!"; print "$x $$s\n";');
    my $d = SoN::Deparse->new;
    is $d->render($w), undef, 'a reference used again: not rendered';
    like $d->gap, qr/an LVALUE reference used more than once/, '... by name';
}
done_testing;
