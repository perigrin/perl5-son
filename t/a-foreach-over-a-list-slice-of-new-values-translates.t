# ABOUTME: A foreach whose list is a list slice of new values only (a sort of a glob's results) hands on
# ABOUTME: temporaries nothing else names: a body storing its item translates; over a named array, refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >$f.json);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), -s "$f.json" );
}
my $gap = qr/GAP: a foreach, map or grep over an item that hands on SVs the walk has no place for \(lslice\)/;
# (FOUND SELF-HOSTING: chalk's t/bootstrap/ir/wire-reads-frees-what-it-checks.t,
# `for my $f ( ( sort glob '...' )[ 0 .. 39 ] ) { ... }`)
my ( $err, $size ) = wire_err('use v5.36; for my $f ((sort lc("B"), lc("A"), lc("C"))[0 .. 1]) { $f .= "!"; print "$f\n" }');
ok $size, 'a wire was produced';
unlike $err, $gap, 'a slice of a sort of new values: translates';
($err) = wire_err('use v5.36; for my $f ((sort glob "/etc/host*")[0 .. 1]) { $f .= "!"; print "$f\n" }');
unlike $err, $gap, 'a slice of a sort of a glob (new names): translates';
($err) = wire_err('use v5.36; my @a = (1, 2); for my $f ((@a)[0]) { $f = 9 } print "@a\n";');
like $err, qr/GAP/, 'a slice of a named array (its own scalars): still refused';
($err) = wire_err('use v5.36; my @a = (1, 2); for my $f ((sort @a)[0]) { $f = 9 } print "@a\n";');
like $err, qr/GAP/, 'a slice of a sort of a named array (its own scalars): still refused';
done_testing;
