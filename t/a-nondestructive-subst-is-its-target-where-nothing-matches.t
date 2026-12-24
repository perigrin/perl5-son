# ABOUTME: `s///r` that matches nothing pushes its target itself, not a copy: where a later item, the callee or
# ABOUTME: a write through @_ may store the target, it is refused by name (seventh final audit, V6).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (seventh final audit, class V6): `(($x =~ s/z/b/r), c())` with
# c storing $x is `9 c` in perl -- no match, so s///r pushed $x -- and the
# wire made the value where it stands, `a c`. `subst` was in %NEW_VALUE for
# every flag.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1);
}
like compile($_), qr/GAP: .*\(subst\)/, "refused: $_" for
    'my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/z/b/r), c()); print "@l\n";',
    'my $x = "a"; sub g { $x = 9; "@_" } print g($x =~ s/z/b/r), "\n";',
    'my $x = "a"; my @l = (($x =~ s/z/b/ir), ($x .= "q")); print "@l\n";',
    'my $x = "a"; sub inc { $_[0] .= "!" } inc($x =~ s/z/y/r); print "$x\n";';
like compile('my $x = "a"; for my $e ($x =~ s/z/b/r) { $x = 9; print "$e\n" }'), qr/GAP/, 'refused: a foreach over it whose body stores the target';
# (nothing later stores the target: lowered)
unlike compile($_), qr/GAP/, "lowered: $_" for
    'my $x = "a"; my $y = $x =~ s/z/b/r; $x = 9; print "$y\n";',
    'my $x = "a"; my @l = (($x =~ s/z/b/r), 3); print "@l\n";',
    'my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ tr/a/b/r), c()); print "@l\n";',
    # (its target a new value: what it hands on is new either way)
    'my $x = "a"; my @l = ((lc($x) =~ s/z/b/r), ($x = 9)); print "@l\n";';
done_testing;
