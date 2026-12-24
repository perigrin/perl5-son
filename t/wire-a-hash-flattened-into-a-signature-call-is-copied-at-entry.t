# ABOUTME: a hash flattened into a call whose callee takes its arguments by a signature is
# ABOUTME: copied at entry: never refused for the callee's stores; a callee reading @_ late still is.
use 5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub refusals ($src) {
    my $f = "$dir/p.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err >/dev/null);
    open my $e, '<', "$dir/err" or die $!;
    return join '', grep { /hash flattened/ } <$e>;
}

# (the callee stores into a package hash and calls on; its signature took %o's values first)
my $class = q{use v5.42; use experimental 'class';
package Q { our %h; sub link ($j) { $h{$j} = 1; return $j } }
class P {
  method run ($j, %o) { return $self->go($j, %o) }
  method go ($j, %o) { my $l; try { $l = Q::link($j) } catch ($e) { return ([], $e) } return $self->go2($l, %o) }
  method go2 ($j, %o) { return ([ map { "$_=$o{$_}" } sort keys %o ], $j) }
}
my ($u, $j) = P->new->run('x', a => 1); print "@$u $j\n";};
is refusals($class), '', 'a method taking a signature: not refused';

my $sub = q{use v5.42; our %x = (a => 1);
sub g ($k, $v) { $x{a} = 9; print "$k $v\n" }
g(%x);};
is refusals($sub), '', 'a sub taking a signature: not refused';

# A CALLEE READING @_ AFTER ITS STORE sees the stored value: still refused.
my $late = q{our %x = (a => 1); sub g { $x{a} = 9; print "@_\n" } g(%x);};
like refusals($late), qr/hash flattened/, 'a callee reading @_ late: refused';

done_testing;
