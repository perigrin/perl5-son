# ABOUTME: `EXPR while COND` in a loop body is a nested loop, as it is in a sub's main line:
# ABOUTME: the body walk hands it to _translate_while_loop instead of reading its `and` as a guard.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (self-host, WireInvariant::check line 123): the loop-body walk
# met the modifier's `enter` as a do-block and its `and` as a guarded
# statement, whose arm ran on through the body's `unstack` to the outer
# loop's `iter`: "untranslatable op inside a guarded arm (arm stopped at
# `iter`, not the join)". The main walk already sends it, from `enter`, to
# _translate_while_loop.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub probe ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return fail("refused: $src") || diag $1 if $err =~ /(GAP: .*)/;
    my $out = SoN::Deparse->new->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    is run_perl($out // ''), run_perl($src), "perl's answer: $src" or diag $out;
}

probe($_) for
    'use v5.36; sub f ($l) { my $n = 0; for my $c (@$l) { my $x = $c; $x-- while $x > 2; $n += $x } return $n } print f([5, 0, 1]), "\n";',
    'use v5.36; sub f ($l) { my $n = 0; for my $c (@$l) { my $x = $c; $x-- while $x && $x > 2; $n += $x } return $n } print f([5, 0, 1]), "\n";',
    'use v5.36; sub f ($l) { my $n = 0; for my $c (@$l) { my $x = $c; $x++ until $x >= 4; $n += $x } return $n } print f([5, 0, 1]), "\n";',
    'use v5.36; sub f ($l) { my $n = 0; for my $c (@$l) { my $x = $c; $n++, $x-- while $x > 2 } return $n } print f([5, 0, 4]), "\n";',
    'use v5.36; sub f ($k) { my $n = 0; my $i = 0; while ($i++ < $k) { my $x = $i; $x-- while $x > 1; $n += $x } return $n } print f(3), "\n";';
done_testing;
