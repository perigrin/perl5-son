# ABOUTME: A call's argument that is a ?: of variables or a `$$r` is held as the scalar perl hands on where
# ABOUTME: the call may store it; `$1`, which the callee's own match may change, is refused by name.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (sixth final audit, U12: ud260 ... uk325). perl hands the callee
# the SV itself, read when it reads @_. The walk passes `($z ? 0 : $x)` as a
# TernaryExpr and `$$r` as a PostfixDeref, both read before the call, yet
# _refuse_args_handed_on counted them as places: `sub g { $x = 9; "@_" }
# g(($z ? 0 : $x))` printed 1 for 9.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub stderr_of ($src) { my $f = file($src); scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null) }

my $gap = qr/GAP: a call's argument perl hands on as an SV \(rv2sv\) is read when/;
like stderr_of($_), $gap, "refused: $_" for
    'my $M = "g"; sub g { "q" =~ /(.)/; "$_[1]" } "k" =~ /(.)/; print scalar(main->$M($1)), "\n";';

# a callee that stores nothing the argument names stays lowered; so does a ?:
# the callee stores an arm of, and a `$$r`, held as the scalar perl hands on
    'my $x = 1; my $r = \$x; sub g { $x = 9; "@_" } print g($$r), "\n";',
    'my $x = 1; my @r = (\$x); sub g { $x = 9; "@_" } print g(${$r[0]}), "\n";',
unlike stderr_of($_), qr/GAP/, "not refused: $_" for
    'my $x = 1; my $z = 0; sub g { $x = 9; "@_" } print g(($z ? 0 : $x)), "\n";',
    'my $x = 1; my $y = 2; my $z = 1; sub g { $x = 9; "@_" } print g(($z ? $x : $y)), "\n";',
    'my $x = 1; my $z = 0; sub g { $x = 9; "@_" } my $f = \&g; print $f->(($z ? 0 : $x)), "\n";',
    'sub h { my $x = 1; my $z = 0; my $f = sub { $x = 9; "@_" }; $f->(($z ? 0 : $x)) } print h(), "\n";',
    # (an arm that is a new value, `[]`, beside a variable the callee stores)
    'my $x = [1]; my $M = "g"; sub g { $x = [1, 2, 3]; scalar @{ $_[1] } } sub f { my $z = shift; main->$M(($z ? [] : $x)) } print f(0), "\n";',
    # (stored by a later argument: held where it was pushed)
    'my $x = 1; my $z = 0; sub f { "@_" } print f(($z ? 0 : $x), $x = 9), "\n";',
    'my $x = 1; my $z = 0; sub g { "@_" } print g(($z ? 0 : $x)), "\n";',
    'my $x = 1; my $r = \$x; sub g { "@_" } print g($$r), "\n";',
    'our $x = 1; sub g { "@_" } print g($x), "\n";',
    'my $w = sub { $_[1] // "n" }; sub f { my ($p) = @_; $w->("i", $p ? ($p) : ()) } print f(3), f(0), "\n";',
    # (a `my` only this sub names, beside a new value `[]`, to a callee not known here: NodeFactory::make)
    'my $M = "g"; sub g { scalar @{ $_[1] } } sub f { my ($v) = @_; main->$M(1, (defined $v ? $v : [])) } print f([1, 2]), f(), "\n";';

done_testing;
