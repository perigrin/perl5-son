# ABOUTME: A hash flattened into a list hands on its value scalars: refused by name where the callee, or a
# ABOUTME: later item (for a hash the walk reads where it was pushed: package, through a reference), may store one.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U15: u/ud41 ud523 ud524 ud527 ud528 uk265
# uk283 uk286 uk287 uk361 uk365). `my %x = (a => 1); sub g { $x{a} = 9;
# "@_" } print g(%x)` printed `a 1` for `a 9`: perl pushes the hash's value
# scalars, which the callee stores before it reads @_; the wire passes the
# hash's value at the call. A package hash or one through a reference is
# read where it was pushed, so a later item's store is lost too
# (`(%$x, $x->{a} = 9)` was `a,1,9` for `a,9,9`); a `my` hash the walk binds
# is read where its list is used, which sees it.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub check ( $src, $want ) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    if ( $err =~ /(GAP: .*)/ ) { return $want eq 'refused' ? pass("refused by name: $src") : fail("refused: $src") || diag $1 }
    return fail("lowered: $src") if $want eq 'refused';
    my $out = SoN::Deparse->new->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    is run_perl($out // ''), run_perl($src), "perl's answer: $src";
}

check( $_, 'refused' ) for
    'my %h = (a=>1); sub g { $h{a} = 9; join ",", @_ } print g(%h), "\n";',
    'our %x = (a => 1); sub g { $x{a} = 9; join ",", @_ } print g(%x), "\n";',
    'my $x = {a=>1}; sub g { $x->{a} = 9; join ",", @_ } print g(%$x), "\n";',
    'my $x = {a=>1}; sub f { join ",", @_ } print f(%$x, $x->{a} = 9), "\n";',
    'my $x = {a=>1}; my @l = (%$x, $x->{a} = 9); print join(",", @l), "\n";',
    'our %x = (a => 1); my $s = join ",", %x, do { $x{a} = 9; "d" }; print "$s\n";',
    'my %x = (a => 1); my $r = \%x; my @l = map { $_ } %$r, do { $x{a} = 9; "d" }; print join(",", @l), "\n";';
# (a `my` hash read where its list is used; a callee that stores nothing of it)
check( $_, 'same' ) for
    'my %h = (a => 1); my @l = (%h, $h{a} = 9); print join(",", @l), "\n";',
    'my %h = (a => 1); sub g { join ",", @_ } print g(%h, $h{a} = 9), "\n";',
    'my %h = (a => 1); my %o; sub g { $o{a} = 9; join ",", @_ } print g(%h), "\n";',
    # (a store through @_ is into the place the call passes: the walk's)
    'my %h = (a => 1); sub w { $_[1] = 2; join ",", @_ } print w(%h), "\n";';
done_testing;
