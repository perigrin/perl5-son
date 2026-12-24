# ABOUTME: A list assignment whose value is read as a list -- in map's or foreach's list, beside
# ABOUTME: another argument, under a reference, counted with an undef target -- is its targets.
use v5.42.0;
use Test2::V0;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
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
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return join '', <$e>;
}
# (docs/research/2026-12-05-list-assign-targets-and-the-caller-s-context.md:
# no new shape -- the targets are demoted, read after the store, handed as
# places; chalk's t/bootstrap/ir/llvm-a-list-assignment-read-as-a-list-is-
# its-targets.t runs them against perl)
for my $src (
    'my $x = 1; my $y = 5; my @m = map { $_ . "m" } (($y, $x) = split(/,/, "7,8")); print "@m\n";',
    'my $x = 1; my $y = 5; for my $e (($y, $x) = split(/,/, "7,8")) { print "$e," } print "\n";',
    'my %h = (k => 1); my @m = map { $_ . "m" } (%h = (k => 7)); print "@m\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x), $x)), "\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f((($y, $x) = split(/,/, "7,8"))), "\n";',
    'my $x = 1; my $y = 5; my $n = () = (($x, undef, $y) = (7, 8, 9)); print "$n\n";',
    'my @a = (1, 2); my $rf = \(@a = (7, 8)); print ref($rf), "\n";',
    'my %h = (k => 1); my $rf = \((%h = (k => 7))); print ref($rf), "\n";',
    'my $x = 1; my $y = 5; my $n = () = (($x, $y) = (7, 8, 9)); print "$n\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f(($x, $y) = ($y, $x)), "\n";',
) {
    unlike err_of($src), qr/GAP/, "lowered: $src";
}
# (perl's LVALUE: a reference to a substring of $x -- t/a-reference-to-a-substr-is-an-lvalue-reference.t)
unlike err_of('my $x = "ab"; my $rf = \((substr($x, 0, 1) = "z")); print ref($rf), "\n";'),
    qr/GAP/, 'a reference to a substr assignment: an LVALUE reference';
# (a hash's list of references, each key a copy: refused by name)
like err_of('my %h; my @r = \((%h = (k => 7, j => 8))); print scalar(@r), "\n";'),
    qr/GAP: a reference to a list assignment into a hash/, 'references to a hash list assignment: refused by name';
# (the pre-pass: a `my` target of a list assignment handed to a call lives in memory)
{
    my $src = 'my ($x, $y) = (1, 5); sub f { join(",", @_) } print f((($y, $x) = split(/,/, "7,8"))), "\n";';
    my $f = "$dir/w.pl"; open my $o, '>', $f or die; print $o $src; close $o;
    my $json = wire_text( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    unlike $json, qr/"record" : true/, 'its first assignment is a store, not a record: the targets live in memory';
}
done_testing;
