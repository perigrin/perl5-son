# ABOUTME: A list assignment from a match, counted in scalar context, is the count of what
# ABOUTME: the match returned: its groups where it matched, 1 with no groups, 0 where it failed.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U8: ue89, ui15-ui18). `my $ok = (my ($p, $q)
# = $s =~ /(z)=(\d)/)` is 0 in perl when the match fails and 2 when it finds
# two groups; the walk counted the match as one value, Constant 1, and
# `if ((my ($p) = $s =~ /(z)/))` took the true arm.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }
sub stderr_of ($src) { my $f = file($src); scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null) }

sub round_trips ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

round_trips($_) for
    'my $s = "x=1,y=2"; my $ok = (my ($p, $q) = $s =~ /(z)=(\d)/); print $ok ? "t" : "f", "[$ok]\n";',
    'my $s = "x=1,y=2"; my $ok = (my ($p, $q) = $s =~ /(x)=(\d)/); print $ok ? "t" : "f", "[$ok]\n";',
    'my $s = "x=1"; my $ok = (my ($p) = $s =~ /x/); my $no = (my ($q) = $s =~ /z/); print "[$ok][$no]\n";',
    'my $s = "x=1"; my $ok = (my ($p) = $s =~ /(?<k>x)(=)(?:1)/x); print "[$ok]\n";',
    'my $s = "x=1"; if ((my ($p) = $s =~ /(z)/)) { print "t\n" } else { print "f\n" }';

# a /g match's count, or a pattern made at run time, is not this rule's
like stderr_of($_), qr/GAP/, "refused: $_" for
    'my $s = "x=1"; my $r = "(x)"; my $ok = (my ($p) = $s =~ /$r/); print "[$ok]\n";';

done_testing;
