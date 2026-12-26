# ABOUTME: `my @r = @x && f()` in list context: the effect arm's value Phi merges each way's
# ABOUTME: list as a fresh array (f's list, or the left side as a one-element list), never a List Phi.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::Wire ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE REGRESSION (f6-fa). e877b01c made the value of an and/or arm that calls
# a Phi at the join (the call ran once, uh31). In LIST context that Phi merged
# the call's List with the left side's scalar and was stamped List, a merge of
# no arrays: chalk refused it ("a phi stamped List", pvm 089, census c089), where
# before it lowered `@ARGV && sort c 3,1,2` as a choice of lists. Perl's value
# is a list either way: the arm's list where it ran, the left side alone (an
# array its count) where it was skipped. So each way is that list, made as a
# fresh array in its own arm, and the Phi merges arrays.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub wire ($src) {
    my $f = file($src);
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    SoN::Wire::by_name(Sereal::Decoder->new->decode($j));
}

sub round_trips ($src) {
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { wire($src) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

my $F = 'use v5.38; sub f { say "f"; (1, 2) } sub c { $a <=> $b }';
my @src = (
    "$F my \@x = (1); my \@r = \@x && f(); say scalar(\@r), \" \@r\";",
    "$F my \@x = ();  my \@r = \@x && f(); say scalar(\@r), \" \@r\";",
    "$F my \@x = ();  my \@r = \@x || f(); say scalar(\@r), \" \@r\";",
    "$F my \$c = 1;   my \@r = (\$c && f()); say scalar(\@r), \" \@r\";",
    "$F my \@r = \@ARGV && sort c 3, 1, 2; say scalar(\@r), \" \@r\";",
);
round_trips($_) for @src;

for my $src (@src) {
    my $nodes = wire($src)->{methods}{'main::__PROGRAM__'}{nodes};
    my %by = map { $_->{id} => $_ } @$nodes;
    my @value_phis = grep { $_->{op} eq 'Phi' && !$_->{fields}{memory} && grep { ($by{$_}{op} // '') eq 'Call' || ($by{$_}{op} // '') eq 'ArrayLiteral' && grep { ($by{$_}{op} // '') eq 'Call' } $by{$_}{inputs}->@* } $_->{inputs}->@* } @$nodes;
    is scalar @value_phis, 1, "one value Phi over the arm's call: $src";
    for my $p (@value_phis) {
        is $p->{stamp}, 'Array', "the Phi merges arrays: $src";
        is [ map { "$by{$_}{op} $by{$_}{stamp}" } $p->{inputs}->@* ], [ ('ArrayLiteral Array') x 2 ],
            "each way is a fresh array: $src";
    }
}

done_testing;
