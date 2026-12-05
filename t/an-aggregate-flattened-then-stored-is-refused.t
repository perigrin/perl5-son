# ABOUTME: An aggregate flattened into a list, with a later item that may store into its elements (its own
# ABOUTME: store, a map writing $_, a call), is refused by name (audit 2, K7): perl's list holds the elements.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (second final audit, class K7): `my @b = (@a, $a[0] = 9)` is
# `9 2 3 9` in perl -- the list holds @a's elements, read when it is used --
# and the graph flattened the literal's constants, `1 2 3 9`.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,json $f 2>&1);
}
# (design B: the refusal is keyed on the property -- a list item perl
# aliases element by element, and a later item that may store into one --
# not on the spelling of the aggregate: docs/plans/2026-11-25-places-everywhere.md)
my $gap = qr/GAP: a list item perl aliases element by element .* is read when its list is used, and a later item may store into or reshape/;
like compile($_), $gap, "refused: $_" for
    'my @a=(1,2,3); my @b=(@a, $a[0]=9); print "@b\n";',
    'my @a=(1,2,3); print "@{[ @a, $a[0]++ ]}\n";',
    'my @a=(1,2,3); my @b=(@a, map { $_++ } @a); print "@b\n";',
    'my @a=(1,2,3); my @b=(@a, ++$a[0]); print "@b\n";';
# (a hash flattened beside a call that stores a value: refused, by the rule of
# the values it hands on)
like compile('our %h=(a=>1); sub f { $h{a}=2; 0 } my @c=(%h, f()); print "@c\n";'), qr/GAP: a hash flattened into a list hands on its value scalars/,
    'refused: a hash flattened beside a call that stores a value';
# (a call that only stores into the array's elements: the slice of its
# elements then, read now -- audit 8, R9; perl's answer through chalk)
unlike compile('my @a=(1,2,3); sub g { $a[0]=9 } my @b=(@a, g()); print "@b\n";'), qr/GAP/, 'lowered: a call that stores an element';
# (a reshape -- a push, a new key -- moves no element the list holds)
unlike compile($_), qr/GAP/, "lowered: $_" for
    'my @a=(1,2,3); my @b=(@a, map { $_*2 } @a); print "@b\n";',
    'my @a=(1,2,3); my @b=(@a, $a[0]); print "@b\n";',
    'my @a=(1,2,3); my @c=(4); my @b=(@a, $c[0]=9); print "@b\n";',
    'our @a=(1); sub w { push @a, 2; 0 } my @c = (@a, w(), @a); print "@c\n";',
    'my @a=(1,2); my @l=(@a, push(@a,3), @a); print "@l\n";',
    'our %h=(a=>1); sub f { $h{b}=2; 0 } my @c=(%h, f()); print scalar(@c),"\n";',
    # (a hash flattened is read where the list is used: lowered to perl's answer)
    'my %h=(a=>1); my @b=(%h, $h{a}=9); print "@b\n";';
done_testing;
