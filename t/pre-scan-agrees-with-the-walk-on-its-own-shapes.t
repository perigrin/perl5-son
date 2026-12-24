# ABOUTME: The pre-scan's facts equal the walk's on small programs of each shape a disagreement was found in
# ABOUTME: (t/pre-scan-agrees-with-the-walk.t's sweep takes most of an hour; this is the quick check of each).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# The eighth final audit moved four probes out of the sweep for disagreeing:
# trs015 (`for my $e (1, 2) { $e++ }` in an eval: the walk rebinds a demoted
# iterator over temporaries on `++`, the scan said no -- the unsafe side, a
# refusal), trq102 (`$_` under a block deref `@{$_}[...]` read as a write),
# trr18 (a list-context range's pad slot read as rebound), trr56.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub disagreements ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my @l = grep { /^ITER \S+ \S+ scan=(\d) walk=(\d)/ && $1 != $2 || /^SLOTS \S+ missed=(\S+) extra=(\S+)/ && ( $1 ne '-' || $2 ne '-' ) }
        split /\n/, scalar qx(ulimit -v 4000000; $^X -Ilib -It/lib -MScanAgree -MO=-q,SoN,sereal,not_package=SoN '$f' 2>&1 >/dev/null);
    return \@l;
}
for my $src (
    'my $v = eval { for my $e (1, 2) { $e++ } 1 }; print $v ? "v" : "died", "\n";',
    'my $s = ""; eval { for my $e (1, 2) { --$e; $s .= $e } 1 }; print "$s\n";',
    'my @a = (1, 2); eval { for my $e (@a) { $e++ } 1 }; print "@a\n";',
    'sub f { 1 } print join(",", map { f(@{$_}[1 .. 2]) } ["add", 1, 2]), "\n";',
    'for my $r (1 .. 5) { my @p = (1, 2); my @x = (map { $_ } 0 .. $#p) } print "\n";',
    'for (1 .. 3) { print "x" if /1/ .. /2/ } print "\n";',
) {
    is disagreements($src), [], "the scan says what the walk finds: $src";
}
done_testing;
