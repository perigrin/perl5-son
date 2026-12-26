# ABOUTME: `my @e; @e = (7, 8) if $f` merges the arm's list with the empty @e as an array:
# ABOUTME: the statement's rebind is stamped Array (or Hash), never left Unknown for a consumer to count.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::Wire ();

# THE DEFECT (sixth final audit, U4: u/un02, un03, uo21): the rebind a void
# `if` builds (_make_rebind) stamped only arms whose stamps were set, and a
# `my @e;` is a pad aggregate LexicalAccess whose stamp comes later; the merge
# went out Unknown, and chalk read it as a scalar -- `print "@e"` printed 2
# (the count) for perl's `7 8`. _make_ternary already joined two arms of
# one aggregate as that aggregate; the rebind now does too.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub nodes ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = SoN::Wire::by_name(Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) ));
    return $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}

for my $c (
    [ 'my $f = 1; my @e; @e = (7, 8) if $f; print "@e\n";',            'Array' ],
    [ 'my $f = 1; my @d; if ($f) { @d = (0) x 2 } print "@d\n";',      'Array' ],
    [ 'my $f = 1; my %h; %h = (a => 1) if $f; print keys %h, "\n";',   'Hash' ],
) {
    my ($t) = grep { $_->{op} eq 'TernaryExpr' && ( $_->{fields}{rebind_arm} // 0 ) } nodes( $c->[0] );
    ok $t, "a rebind: $c->[0]";
    is $t && $t->{stamp}, $c->[1], "stamped $c->[1]: $c->[0]";
}

done_testing;
