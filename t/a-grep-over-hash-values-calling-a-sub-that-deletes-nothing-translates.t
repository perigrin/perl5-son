# ABOUTME: A map or grep over a hash's values whose body calls a sub is refused only when that call may delete:
# ABOUTME: a delete elsewhere in the program does not make a reading sub's call one.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
my $gap = qr/GAP: a foreach, map or grep over a hash's values whose body may delete/;
# (the program deletes elsewhere: the called sub only reads)
my $reads = wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { $v > 1 } sub zap { delete $x{j} } print scalar(grep { big($_) } values %x), "\n"; zap();');
unlike $reads, qr/compilation errors/, 'it compiles';
unlike $reads, $gap, 'a call of a sub that only reads, with a delete elsewhere, translates';
like wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { delete $x{j}; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'),
    $gap, 'a call of a sub that deletes from the hash is refused';
like wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { my $r = \%x; delete $r->{j}; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'),
    $gap, 'a call of a sub that deletes through a reference is refused';
like wire_err('use v5.36; my %x = (k => 1, j => 2); sub zap { delete $x{j} } sub app ($f) { scalar grep { $f->($_) } values %x } print app(\&zap), "\n";'),
    $gap, 'a call of an unknown code ref is refused';
like wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { %x = (); $v > 1 } print scalar(grep { big($_) } values %x), "\n";'),
    qr/GAP/, 'a call of a sub that empties the hash is refused';
like wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { undef %x; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'),
    qr/GAP/, 'a call of a sub that undefines the hash is refused';
done_testing;
