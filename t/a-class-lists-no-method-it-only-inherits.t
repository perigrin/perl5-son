# ABOUTME: A class's {methods} on the wire lists only what it declares: a method perl's method cache
# ABOUTME: put in its stash (an inherited one looked up, GvCVGEN set) is its parent's, never its own.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
sub wire ($src) {
    my $f = "$dir/p.pl";
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    return eval { Sereal::Decoder->new->decode($out) } // {};
}

# (FOUND SELF-HOSTING: the ratchet lost three files -- `$self->inputs` in
# Chalk::IR::Node::Concat, a :reader of Chalk::IR::Node, looked up with
# ->can by closed_method, cached in Concat's stash and listed as
# Concat::inputs: a sub with no graph, "has no Return")
my $w = wire(<<'EOF');
use v5.42; use experimental 'class';
class B1 { field $x :param :reader = 3; method y { 1 } }
class S1 :isa(B1) { method twice { return $self->x * 2 + $self->y } }
BEGIN { S1->can('x'); S1->can('y') }
print S1->new(x => 4)->twice, "\n";
EOF
ok $w->{classes}{S1}, 'S1 is on the wire';
is [ sort keys( ( $w->{classes}{S1}{methods} // {} )->%* ) ], ['twice'], 'S1 lists only the method it declares';
is $w->{classes}{B1}{methods}{x}, 'B1::x', 'the reader stays its declaring class\'s';
done_testing;
