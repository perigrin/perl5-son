# ABOUTME: `g(scalar(@$x))` hands g the array's count: a call's argument is in lvalue
# ABOUTME: context (OPf_MOD), but only OPf_REF or an :lvalue sub's return wants the array.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U10: uk523, uk524, un68, un72, un75, uo41,
# uo42). A call's argument carries OPf_MOD, and the scalar rv2av handler
# skipped every OPf_REF|OPf_MOD op as wanting the aggregate itself, so the
# reference was passed: `g(scalar(@$x))` printed ARRAY(0x...) for 2. perl's
# pp_rv2av hands on the array only for OPf_REF, or OPpMAYBE_LVSUB in an
# :lvalue sub's return; anything else in scalar context is the count.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub round_trips ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

round_trips($_) for
    q{my $x = [1, 2]; sub g { push @$x, 9; "@_" } print g(scalar(@$x)), "\n";},
    'my $x = [1, 2]; sub g { "@_" } print g(scalar(@$x)), "\n";',
    'my $x = [[1, 2, 3]]; sub g { "@_" } print g(scalar(@{$x->[0]})), "\n";',
    'my %h = (l => [1, 2]); sub g { "@_" } print g(scalar(@{$h{l}})), "\n";',
    'my $x = { a => 1, b => 2 }; sub g { "@_" } print g(scalar(keys %$x)), "\n";';

done_testing;
