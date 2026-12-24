# ABOUTME: A sub's return list (`return LIST` or its last list) that flattens an array or hash a later item
# ABOUTME: may store into is refused by name, as the same list is anywhere else (seventh final audit, V1).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (seventh final audit, class V1): `sub r { return (@$r, c()) }`
# with c storing $r->[1] is `1,9,c` in perl -- the return list holds the
# elements, copied when the sub leaves -- and the wire flattened @$r at the
# memory before the call, `1,2,c`. A return list's items have no context
# of their own (perl decides it when the sub runs), so the lists rule, which
# asked for list context, never saw them.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1);
}
my $gap = qr/GAP: a list item perl aliases element by element .* is read when its list is used, and a later item may store into or reshape/;
like compile($_), $gap, "refused: $_" for
    'sub r { my %h = (a => 1); return (%h, c(\%h)) } sub c { $_[0]{a} = 9; "c" } print join(",", r()), "\n";',
    'sub r { my @a = (1, 2); return (@a, c(\@a)) } sub c { $_[0][1] = 9; "c" } print join(",", r()), "\n";',
    # (a `my` aggregate of the sub handed to a call by reference: in any list)
    'sub r { my @a = (1, 2); my @l = (@a, c(\@a)); "@l" } sub c { $_[0][1] = 9; "c" } print r(), "\n";';
# (a later item that only stores into its elements: the elements there when
# it was pushed, read when the list is used -- a slice of its indices then,
# read now; audit 8, R9. Each prints perl's answer through chalk.)
unlike compile($_), qr/GAP/, "lowered: $_" for
    'my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c()) } print join(",", r()), "\n";',
    'my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { (@$r, c()) } print join(",", r()), "\n";',
    'my $r = [1, 2]; sub r { return (@$r, ($r->[0] = 9)) } my @l = r(); print "@l\n";',
    'our @x = (1, 2); sub c { $x[1] = 9; "c" } sub r { return (@x, c()) } print join(",", r()), "\n";',
    'my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c(), @$r) } print join(",", r()), "\n";';
# (nothing later stores into it: lowered)
unlike compile($_), qr/GAP/, "lowered: $_" for
    'my $r = [1, 2]; sub r { return (@$r, $r->[0]) } print join(",", r()), "\n";',
    'my $r = [1, 2]; sub r { return (@$r, map { $_ * 2 } @$r) } print join(",", r()), "\n";',
    'my @a = (1, 2); sub r { return (@a, 3) } print join(",", r()), "\n";';
done_testing;
