# ABOUTME: A code ref bound once to an anonymous sub is still that sub where another closure only calls it:
# ABOUTME: a foreach iterator passed to it is a known callee's argument. One a closure stores: what it may hand on is held.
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
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >$f.json);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
my $gap = qr/GAP: a call's value that may alias a foreach iterator/;
# (FOUND SELF-HOSTING: chalk's WireReads.pm check -- `$t = $container->($t)`
# in a foreach, $container also called from the $place_class closure)
my $prog = q{use v5.36;
sub f {
    my %by = (1 => { op => 'S', in => 2 }, 2 => { op => 'X' });
    my %m;
    my $c = sub ($n) { $by{ $n->{in} } };
    OTHER
    for my $t ( map { $by{$_} } 1, 2 ) { $t = $c->($t) while $t && $t->{op} eq 'S'; $m{ $t->{op} } = 1 }
    return join ',', sort keys %m;
}
print f(), "\n";
};
my sub with ($other) { $prog =~ s/OTHER/$other/r }

unlike wire_err( with(q{my $k = sub ($n) { $c->($n) };}) ), $gap, 'a closure that only calls the code ref: the callee is known';
unlike wire_err( with(q{my $k = sub { $c = sub { \$_[0] } };}) ), $gap, 'a closure that stores it: lowered, what the call hands on held as the scalar';
unlike wire_err( with(q{my $k = sub { my $j = sub { $c = sub { \$_[0] } } };}) ), $gap, 'a closure nested in one, storing it: lowered';
done_testing;
