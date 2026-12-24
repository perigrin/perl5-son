# ABOUTME: A list assignment as a call's argument hands the call each of its targets; where the wire would
# ABOUTME: pass one target for all of them it is refused by name, as in a plain list (seventh final audit, V3).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (seventh final audit, class V3): `f($x, (($x, $y) = ($y, $x)))`
# is `5,5,1` in perl -- the assignment hands on $x and $y -- and the wire's
# call was `Call [$x, $x, $x]`, `5,5,5`. In a plain list the same item is
# refused by name ("a list item perl hands on as an SV (aassign)").

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1);
}
like compile($_), qr/GAP: .*\(aassign\)/, "refused: $_" for
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x))), "\n";',
    'my $x = 1; my $y = 5; my $f = sub { join(",", @_) }; print $f->($y, (($x, $y) = ($y, $x))), "\n";',
    'my ($x, $y, $z) = (1, 2, 3); sub f { join(",", @_) } print f($z, (($x, $y, $z) = ($z, $x, $y))), "\n";';
# (a callee storing through @_: refused, by the older rule for an assignment argument)
like compile('my ($x, $y); sub inc { $_[0] .= "!" } inc(($x, $y) = (1, 2)); print "$x\n";'), qr/GAP/, 'refused: a callee storing $_[0] of a list assignment';
# (alone, to a callee that only reads @_: perl's answer)
unlike compile($_), qr/GAP/, "lowered: $_" for
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f((($x, $y) = ($y, $x))), "\n";',
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f((($x, $y) = (7, 8))), "\n";',
    # (beside another argument, with new values on the right)
    'my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = (8, 9))), "\n";';
done_testing;
