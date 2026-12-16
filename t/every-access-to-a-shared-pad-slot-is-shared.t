# ABOUTME: Every LexicalAccess of a file lexical a named sub shares carries `shared`, the subject
# ABOUTME: of s///r and tr///r included -- set by rule where the node is made, not per site.
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);

# THE DEFECT (sixth final audit, U11: ud417-ud425, uk373-uk411). Each site that
# builds a LexicalAccess set `shared` by hand from the shared-slot set; the s///r and
# tr///r subject did not, so of three reads of one closed-over $x it alone was a
# local slot, and chalk read a copy the sub's store never reached:
#     my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/a/b/r), c());
#     perl  b,c      chalk  ,c

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o;
    JSON::PP->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>/dev/null) );
}

for my $src (
    'my $x = "a"; sub c { $x = 9 } print uc($x); print $x =~ s/a/b/r;',
    'my $x = "a"; sub c { $x = 9 } print uc($x); print $x =~ tr/a/b/r;',
    'my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/a/b/r), c()); print "@l\n";',
    'my $x = "a"; sub g { $x = 9; "@_" } print g(lc($x =~ s/a/B/r)), "\n";') {
    my $m = wire($src)->{methods};
    my @x = grep { $_->{op} eq 'LexicalAccess' && $_->{fields}{symbol} eq 'x' }
        map { $m->{$_}{nodes}->@* } sort keys %$m;
    ok scalar @x, "reads x: $src";
    is [ map { $_->{fields}{shared} // 0 } @x ], [ map { 1 } @x ], "every x is shared: $src";
}

done_testing;
