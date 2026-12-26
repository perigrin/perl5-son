# ABOUTME: An array or hash a list assign fills beside other targets (`($x, @q) = ...`), bound before from a list:
# ABOUTME: a read after it is of what it was given, not of the first list. Deparsed, each prints as perl does.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Deparse;

my @src = (
    'sub f { my @q = (4,5); my $x; ($x, @q) = (6,7); print "$x @q\n" } f();',
    'my @r = (9, 9); my $x; sub g { return (1,2,3) } ($x, @r) = g(); print "$x @r\n";',
    'sub f { my @q = (4,5); my $n = @q; my $x; ($x, @q) = (6,7,8); print "$n $x @q ", scalar(@q), "\n" } f();',
    'sub f { my @q = (4,5); my $x; ($x, @q) = @q; print "$x @q\n" } f();',
    'sub f { my @q = (1..5); my $s = 0; my $k = 0; while (@q && $k++ < 9) { my $x; ($x, @q) = @q; $s += $x } print "$s ", scalar(@q), "\n" } f();',
    'sub f ($c) { my @q = (4,5); my $x = 0; if ($c) { ($x, @q) = (6,7) } print "$x @q\n" } f(0); f(1);',
    'sub f { my @q = (4,5); my $r = \@q; my $x; ($x, @q) = (6,7); print "$x @q @$r\n" } f();',
    'sub f { my %h = (a => 1); my $x; ($x, %h) = (6, b => 7); print join(",", $x, map { "$_$h{$_}" } sort keys %h), "\n" } f();',
    'sub f { my @q = (4,5); my @s = @q; my $x; ($x, @q) = (6,7); print "@s|@q\n" } f();',
    'sub f { my @q = (4,5); my $x; ($x, @q) = (1); print "$x [@q]\n" } f();',
    'sub f { my @q = (4,5); for my $i (1..2) { my $x; ($x, @q) = (@q, $i); print "$x @q\n" } } f();',
    'sub f { my $x = 1; my @q = ($x, 2); ($x, @q) = ($q[1], $x, $q[0]); print "$x @q\n" } f();',
    'sub f { my @q = (4,5); my $n = (my $x, @q) = (6,7,8); print "$n $x @q\n" } f();',
    'sub f { my @q = (4,5); (undef, @q) = @q; print "@q\n" } f();',
);
for my $src (@src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; $src\n";
    close $fh;
    my $wire = qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null);
    my $text = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode($wire) ) };
    ok defined $text, "on the wire, and deparses: $src" or do { diag $@; next };
    my ( $oh, $out ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $oh $text;
    close $oh;
    is scalar qx(timeout 10 $^X $out 2>&1), scalar qx($^X $pl), $src;
}
done_testing;
