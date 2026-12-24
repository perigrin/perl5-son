# ABOUTME: A map or grep over a hash's values whose body may delete an entry walks an AliasList, the values'
# ABOUTME: own scalars; one whose body only reads, a delete elsewhere in the program, walks the values.
use v5.42.0;
use Test2::V0;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
use File::Temp qw(tempdir);
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
sub alias_lists ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = wire_text( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    return scalar( () = $json =~ /"op" : "AliasList"/g );
}
# (the program deletes elsewhere: the called sub only reads)
my $reads = wire_err('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { $v > 1 } sub zap { delete $x{j} } print scalar(grep { big($_) } values %x), "\n"; zap();');
unlike $reads, qr/compilation errors/, 'it compiles';
unlike $reads, qr/GAP/, 'a call of a sub that only reads, with a delete elsewhere, translates';
is alias_lists('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { delete $x{j}; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'), 1, 'a call of a sub that deletes from the hash walks the scalars';
is alias_lists('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { my $r = \%x; delete $r->{j}; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'), 1, 'a call of a sub that deletes through a reference walks the scalars';
is alias_lists('use v5.36; my %x = (k => 1, j => 2); sub zap { delete $x{j} } sub app ($f) { scalar grep { $f->($_) } values %x } print app(\&zap), "\n";'), 1, 'a call of an unknown code ref walks the scalars';
is alias_lists('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { %x = (); $v > 1 } print scalar(grep { big($_) } values %x), "\n";'), 1, 'a call of a sub that empties the hash walks the scalars';
is alias_lists('use v5.36; my %x = (k => 1, j => 2); sub big ($v) { undef %x; $v > 1 } print scalar(grep { big($_) } values %x), "\n";'), 1, 'a call of a sub that undefines the hash walks the scalars';
done_testing;
