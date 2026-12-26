# ABOUTME: `my $v = $c && t(2) < 3` runs t once: the value of an arm that holds a call
# ABOUTME: is a Phi at the join, not an And over a node only the taken arm computed.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (f6 item 1, found under uh31). An `and`/`or` in value context
# whose arm holds a call builds an If, walks the arm on its taken Proj, then
# built And(lhs, arm value) on the merged path. An arm that is just the call
# read the call node itself; one that computes FROM the call (`t(2) < 3`,
# `!t(2)`, `t(2) + t(3)`) handed the consumer a value tree the backend emits
# again, so the call ran twice. Measured on chalk, perl 5.42 prints t1 t2:
#     my $c = t(1); my $v = $c && t(2) < 3;    chalk  t1 t2 t2
# A pinned read already took the Phi (a tied FETCH twice); a call is the same.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub wire ($src) {
    my $f = file($src);
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    Sereal::Decoder->new->decode($j);
}

sub round_trips ($src) {
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { wire($src) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

my $T = 'use v5.38; sub t { say "t$_[0]"; $_[0] } my $c = t(1); my $z = t(0);';
my @src = (
    "$T my \$v = \$c && t(2) < 3; say \"v=\$v\";",
    "$T my \$v = \$c && !t(2); say \"v=[\$v]\";",
    "$T my \$v = \$c && t(2) + t(3); say \"v=\$v\";",
    "$T my \$v = \$z || t(2) == 2; say \"v=\$v\";",
    "$T my \$v = \$z && t(2) < 3; say \"v=[\$v]\";",
    "$T if (\$c && t(2) < 3) { say 'y' }",
);
round_trips($_) for @src;

# the value is not an And/Or that reads a call only the taken arm made
for my $src (@src[0..4]) {
    my $nodes = wire($src)->{methods}{'main::__PROGRAM__'}{nodes};
    my %by = map { $_->{id} => $_ } @$nodes;
    my $calls_under = sub ($id, $seen = {}) {
        return 0 if $seen->{$id}++;
        my $x = $by{$id} or return 0;
        return 1 if ($x->{op} // '') =~ /Call/;
        return grep { __SUB__->($_, $seen) } ($x->{inputs} // [])->@*;
    };
    my @bad = grep { ($_->{op} // '') =~ /^(And|Or)$/ && grep { $calls_under->($_) } $_->{inputs}->@* } @$nodes;
    is scalar @bad, 0, "no And/Or over the arm's call: $src";
}

done_testing;
