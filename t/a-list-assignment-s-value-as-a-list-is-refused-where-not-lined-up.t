# ABOUTME: A list assignment whose value is read as a list -- in map's or foreach's list, beside
# ABOUTME: another argument, under a reference, counted with an undef target -- is refused by name.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

# Eighth final audit, R8 (trs206-trs226, trb291-trb817), R17 (trs222 trs224
# trb431), R18 (trs229 trb238 trb297 trb812): perl's list assignment in list
# context is each of its targets (as lvalues); the wire carries that only for
# a lone argument of a call. In map's list it was nothing, beside another
# argument the wrong places, `\(@a = ...)` one ARRAY reference, `() = ((
# $x, undef, $y) = ...)` a count of 1.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub err_of ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return join '', <$e>;
}
my $GAP = qr/GAP: a list assignment whose value is read as a list|GAP: a reference to an assignment/;
for my $src (
    'my $x = 1; my $y = 5; my @m = map { $_ . "m" } (($y, $x) = split(/,/, "7,8")); print "@m\n";',
    'my $x = 1; my $y = 5; for my $e (($y, $x) = split(/,/, "7,8")) { print "$e," } print "\n";',
    'my %h = (k => 1); my @m = map { $_ . "m" } (%h = (k => 7)); print "@m\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x), $x)), "\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f((($y, $x) = split(/,/, "7,8"))), "\n";',
    'my $x = 1; my $y = 5; my $n = () = (($x, undef, $y) = (7, 8, 9)); print "$n\n";',
    'my @a = (1, 2); my $rf = \(@a = (7, 8)); print ref($rf), "\n";',
    'my $x = "ab"; my $rf = \((substr($x, 0, 1) = "z")); print ref($rf), "\n";',
) {
    like err_of($src), $GAP, "refused by name: $src";
}
for my $src (
    'my $x = 1; my $y = 5; my $n = () = (($x, $y) = (7, 8, 9)); print "$n\n";',
    'my ($x, $y) = (1, 5); my $n = (($x, $y) = (7, 8, 9)); print "$n\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f(($x, $y) = ($y, $x)), "\n";',
) {
    unlike err_of($src), qr/GAP/, "lowered: $src";
}

done_testing;
