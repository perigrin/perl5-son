# ABOUTME: A sub whose value is a merge (early return, ?:) with a way that gives a list in its caller's
# ABOUTME: list context -- keys, a match, localtime, caller, a call of no stated context, `()` -- is refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

# Eighth final audit, R11 (trs184-trs200, trd0346-trd0364) and R16 (trs338,
# trj068-trj079): the merge of the exits is a Phi of one value per way, and
# the way that perl evaluates in its caller's context -- `keys %e`, a match,
# `localtime(0)`, `caller`, `$f->()`, `t($x - 1)`, `()` -- was taken as one
# value (keys of an empty hash: 1 item for 0). The wire has no list Phi
# with a scalar face for these: refused by name.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub err_of ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return join '', <$e>;
}
my $GAP = qr/GAP: a sub whose value merges a way perl evaluates in its caller's context/;
for my $src (
    'my %e; sub r { my $x = shift; return "t" if $x; keys %e } my @a = r(0); print scalar(@a), "\n";',
    'my $s = "ab"; sub r { my $x = shift; return "t" if $x; $s =~ /(a)(b)/ } my @a = r(0); print scalar(@a), "\n";',
    'sub t { my ($f, $x) = @_; $x ? "n" : $f->() } my @a = t(sub { () }, 0); print scalar(@a), "\n";',
    'sub t { my $x = shift; return "n" if $x > 2; $x ? t($x - 1) : () } my @a = t(2); print scalar(@a), "\n";',
) {
    like err_of($src), $GAP, "refused by name: $src";
}
# (a lone caller is refused where it is the value, by its own name)
like err_of('sub r { my $x = shift; return "t" if $x; caller } sub w { r(0) } my @a = w(); print scalar(@a), "\n";'),
    qr/GAP: a sub whose value is caller's/, 'caller: refused by name';
# (localtime carries both faces, a list and its date: the merge has both -- trs198 SAME)
unlike err_of('sub r { my $x = shift; return "t" if $x; localtime(0) } my @a = r(0); print scalar(@a), "\n";'), qr/GAP/,
    'localtime: both faces merged';
for my $src (
    'sub e0 { () } sub r { my $x = shift; return "t" if $x; e0() } my @a = r(0); print scalar(@a), "\n";',
    'my $y = 3; sub r { my $x = shift; return "t" if $x; $y } my @a = r(0); print scalar(@a), "\n";',
    'my %e; sub r { keys %e } my @a = r(0); print scalar(@a), "\n";',
) {
    unlike err_of($src), qr/GAP/, "lowered: $src";
}

done_testing;
