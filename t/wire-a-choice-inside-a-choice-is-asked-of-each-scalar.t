# ABOUTME: `f(($c ? ("s", $x // "", $d ? "y" : "") : ()), g())` is refused only where g() may store $x itself:
# ABOUTME: a choice inside a ?:'s arm is no one place, and any effect of g's at all refused it.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT: PostfixDeref::content_hash of chalk's lib, a join of such a list
# and a method call. What asks to be held looked at each scalar the choice
# hands on and found none stored; the refusal looked at the arm, which has no
# place, and refused for a store into anything.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub stderr_of ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!; print $o $src; close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>&1 >/dev/null);
}

my $sub = 'our $N = 0; sub g { $N++; "g" } sub f { my ($c, $x, $d) = @_; ';
unlike stderr_of( $sub . $_ . ' } print f(1, "x"), f(0), "\n";' ), qr/GAP/, "not refused: $_" for
    'join "|", "s", ($c ? ("s", $x // "", $d ? "y" : "") : ()), g()',
    'join "|", "s", ($c ? $x // "u" : "n"), g()',
    'my $s = ($c ? ($d || $x) : "n") . g(); $s';

# a store into the scalar itself is still held or refused, never read early
like stderr_of('our $X = 1; sub g { $X = 9; "g" } sub f { my ($c, $d) = @_; my $s = ($c ? ($d || $X) : "n") . g(); $s } print f(1), "\n";'),
    qr/GAP: an SV operand handed on by \?:/, 'refused: the later call stores the package scalar the inner choice hands on';

done_testing;
