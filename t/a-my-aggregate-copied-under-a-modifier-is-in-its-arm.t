# ABOUTME: `my @e = @_ if C` (a `my` aggregate copied from a container under a modifier) is
# ABOUTME: placed where it stands, so the modifier builds an If and the copy follows its Proj.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Verify;

# THE DEFECT (f8 merge, probe u/uo16):
#
#     sub f { my $c = shift; my @e = @_ if $c; "@e" }
#
# A `my` aggregate copied from a container (@_ in a sub that shifts it, a
# `my` aggregate a list assign bound) is pinned where it stands (the aassign
# handler's $copies_container), but the `and` scan asking "does this arm
# need control flow" took the sole `my` target for a rebinding and built no
# If: the copy hung off the control beside the merge (two successors, the
# copy a control sink), made whether or not C held. f8-b's @_ copy for a sub
# that changes @_ whole brought it to uo16; `my ($c, @a) = @_; my @e = @a
# if $c` had it before.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

sub wire ($src) {
    my $f = "$dir/p" . ++$n . ".pl";
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    return eval { Sereal::Decoder->new->decode($json) };
}

for my $src (
    q{sub f { my $c = shift; my @e = @_ if $c; "@e" } print f(1, 5, 6), "\n";},
    q{sub f { my $c = shift; my @e = @_ unless $c; "@e" } print f(0, 5, 6), "\n";},
    q{sub f { my $c = shift; my %h = @_ if $c; join ",", %h } print f(1, 5, 6), "\n";},
    q{sub f { my ($c, @a) = @_; my @e = @a if $c; "@e" } print f(1, 5, 6), "\n";},
    q{sub f { my ($c, %o) = @_; my %h = %o if $c; join ",", %h } print f(1, a => 2), "\n";},
    q{sub f { my $c = shift; $c and my @e = @_; "@e" } print f(1, 5, 6), "\n";},
) {
    my $w = wire($src);
    ok $w, "a wire: $src" or do { diag `cat $dir/err`; next };
    is [ SoN::Verify::verify($w)->{violations}->@* ], [], '... that verifies';
}

done_testing;
