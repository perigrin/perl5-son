# ABOUTME: With the peephole pass suppressed, code that runs while the program compiles still runs as perl's:
# ABOUTME: rpeep links a sort's block (unlinked, it ran itself: a segfault) and marks a list assignment that needs copies.
use v5.42.0;
use Test2::V0;
use File::Temp ();

# Each in a child: a sort block left unlinked recurses until the stack is gone.
my $dir = File::Temp->newdir;
my $n = 0;
sub answers ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $h, '>', $f or die $!;
    print $h "BEGIN { require SoN; SoN::OptSuppress::suppress_peep() if \$ENV{NOPEEP} }\nno warnings; $src";
    close $h;
    my @inc = map { "-I$_" } grep { !ref } @INC;
    return map { local $ENV{NOPEEP} = $_; my $out = qx($^X @inc $f 2>&1); "$out(" . ( $? & 127 ) . ')' } 0, 1;
}
for my $src (
    'print sort { length($a) <=> length($b) || $a cmp $b } qw(ccc a bb);',
    'print sort { my $x = $a; my $y = $b; $x cmp $y } qw(c a b);',
    'sub s1 { sort { $a % 3 <=> $b % 3 or $a <=> $b } @_ } print s1(5, 4, 3); print map { join "", s1(@$_) } [ 9, 1 ], [ 2, 6 ];',
    'my @l = map { [ $_, -$_ ] } 1 .. 3; print map { $_->[0] } sort { $a->[1] <=> $b->[1] || 0 } grep { (sort { $b <=> $a || 0 } @$_)[0] } @l;',
    'my ($x, $y) = (1, 2); ($x, $y) = ($y, $x); print "$x$y";',
    'our ($p, $q) = (1, 2); ($p, $q) = ($q, $p); print "$p$q";',
    'my @a = (1, 2, 3); @a[0, 1] = @a[1, 0]; print "@a"; my ($h, @r) = @a; ($h, @r) = (@r, $h); print "$h@r"; @a = (9, @a); print "@a";',
    'my %h = (a => 1, b => 2); @h{qw(a b)} = @h{qw(b a)}; print map { "$_$h{$_}" } sort keys %h; %h = (%h, c => 3); print scalar keys %h;',
) {
    my ( $perl, $suppressed ) = answers($src);
    is $suppressed, $perl, $src;
}
done_testing;
