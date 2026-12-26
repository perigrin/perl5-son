# ABOUTME: A foreach, map or grep item perl aliases but the wire holds as a value (a deref, a slice,
# ABOUTME: sort/grep/reverse of scalars, a hash's values) is refused by name where the body may store it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U13: u/uk114 uk120 uk126 uk132 uk138 uk144
# uk150 uk156 uk198 uk282 uk330 uk456 uk606 uk612 uk618; U15's foreach:
# uk270 uk288 uk366). _refuse_aliased_call_list passed `$$r` (an rv2sv not
# of a glob) as if the walk aliased it as its place, a slice as if a later
# check took its aggregate, sort/grep/reverse as if only their aggregates
# were aliased, and a hash flattened as an array's place. Each is a value on
# the wire: the body's store was not seen (`for my $e ($$r) { $x = 9 }`
# gave 1 for 9).

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

# check($src, $want): 'refused', or 'same' (perl's answer through the deparser)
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
    'my $x = 1; my $r = \$x; my @o; for my $e ($$r) { $x = 9; push @o, $e } print "@o\n";',
    'our $x = 1; my @o; for my $e (${"x"}) { $x = 9; push @o, $e } print "@o\n";',
    'my @x = (1, 2); for my $e (@x[0, 1]) { shift @x; print $e }',
    'my %x = (a => 1, b => 2); for my $e (@x{qw(a b)}) { delete $x{b}; print $e }',
    'our @x = (1, 2); my $c = $ARGV[0] ? sub { 1 } : sub { 2 }; for my $e (@x[0, 1]) { $c->(); shift @x; print $e }',
    'our @x = (1, 2); sub f { shift @x } for my $e (@x[0, 1]) { f(); print $e }',
    'my $r = [1, 2]; for my $e ($r->@[0, 1]) { shift @$r; print $e }',
    'my $x = 1; my @o; for my $e (sort($x)) { $x = 9; push @o, $e } print "@o\n";',
    'my $x = 1; my @o; for my $e (grep({ 1 } $x)) { $x = 9; push @o, $e } print "@o\n";',
    'my $x = 1; my @o; for my $e (reverse($x, 2)) { $x = 9; push @o, $e } print "@o\n";',
    'my %x = (a => 1); my @o; for my $e (%x) { $x{a} = 9; push @o, $e } print "@o\n";',
    'our %x = (a => 1); my @o; for my $e (%x) { $x{a} = 9; push @o, $e } print "@o\n";';
# (a slice's elements, stored: walked as its aliases)
# (the body stores nothing they hold: lowered as before)
check( $_, 'same' ) for
    # (a callee that takes from some array it is handed: chalk's phi_type)
    'use v5.36; sub g ($q) { shift @$q; 1 } sub f ($r) { scalar grep { g([$_]) } $r->@[1, 2] } print f([1, 2, 3]), "\n";',
    'my @x = (1, 2); my @o; for my $e (@x[0, 1]) { $x[0] = 9; push @o, $e } print "@o\n";',
    'my %x = (a => 1); my @o; for my $e (@x{"a"}) { $x{a} = 9; push @o, $e } print "@o\n";',
    'my $x = 1; my $r = \$x; my @o; for my $e ($$r) { push @o, $e } print "@o\n";',
    'my @x = (1, 2); my @o; my $y; for my $e (@x[0, 1]) { $y = 9; push @o, $e } print "@o\n";';
done_testing;
