# ABOUTME: V6 reads a 4-argument substr's target through the Coerce the typing pass puts on it:
# ABOUTME: the variable is the Call's place, not a value read at no version (audit 16, kh050, kf105).
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    open my $o, '>', "$dir/p.pl" or die $!;
    print $o $src;
    close $o;
    return JSON::PP->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,json $dir/p.pl 2>/dev/null) );
}
sub unversioned ($w) { [ map { "$_->{op}#$_->{node} $_->{rule}" } grep { $_->{rule} =~ /^read-unversioned/ } SoN::Verify::verify($w)->{violations}->@* ] }

is unversioned( wire q{our $g = "abc"; substr($g, 0, 1, "Z"); print "[$g]\n";} ), [], 'a package scalar: clean';
is unversioned( wire q{my %h = (a => 'ab'); for (@h{qw(a)}) { substr($_, 0, 1, 'Q'); print "[$_]" } print "\n";} ), [], 'the loop topic: clean';

# THE MUTATION: a value use of the same Coerce -- the print reads it -- is a
# read at no version, and stays rejected.
{   my $w = wire q{our $g = "abc"; substr($g, 0, 1, "Z"); print "[$g]\n";};
    my $nodes = $w->{methods}{'main::__PROGRAM__'}{nodes};
    my %by = map { $_->{id} => $_ } @$nodes;
    my ($c) = grep { $_->{op} eq 'Coerce' && ( $by{ $_->{inputs}[0] }{op} // '' ) eq 'EntryDef' } @$nodes;
    ok $c, 'the wire has the typed target';
    my ($cat) = grep { $_->{op} eq 'Concat' } @$nodes;
    $cat->{inputs}[1] = $c->{id};
    like unversioned($w), [qr/^EntryDef#\d+ read-unversioned:package$/], 'the Coerce read as a value: rejected';
}
done_testing;
