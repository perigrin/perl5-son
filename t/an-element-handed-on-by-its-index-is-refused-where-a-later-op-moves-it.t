# ABOUTME: An element handed on by its index, or an array flattened, is refused by name where a later
# ABOUTME: operand (or a map body) moves the container's elements; push moves no element at an index from the front.
use v5.42.0;
use Test2::V0;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U16: u/ud104 ud109 ud110 ud112 ud114 ud115
# ud116 ud118 ud120 ud122 ud68 ud86 ud92 ud96 uk202 uk208 uk212 uk214 uk215
# uk216 uk218 uk220 uk221 uk520). Perl hands on the element's scalar; the
# wire's item is `Subscript [@x, 0] place=true`, read when the consumer runs,
# after an `unshift` (or a push, against a negative index; a shift, a
# delete) named another scalar by that index. A flattened array handed to a
# call or a map is read after a later push or shift (`f(@a, push @a, 9)` was
# `1,2,3,9,4` for `1,2,3,4`).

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

my $f = 'sub f { join ",", map { $_ // "u" } @_ }';
check( $_, 'refused' ) for
    "my \@a = (1,2,3); $f print f(\$a[0], shift \@a), qq{\\n};",
    "my \@a = (1,2,3); $f print f(\$a[0], unshift \@a, 9), qq{\\n};",
    "my \@a = (1,2,3); sub c { unshift \@a, 9; 'c' } $f print f(\$a[0], c()), qq{\\n};",
    "my \@a = (1,2,3); $f print f(\$a[-1], push \@a, 9), qq{\\n};",
    "my %h = (a=>1); $f print f(\$h{a}, delete \$h{a}), qq{\\n};",
    "my \@a = (1,2,3); $f print f(\@a, push \@a, 9), qq{\\n};",
    "my \@a = (1,2,3); $f print f(\@a, shift \@a), qq{\\n};",
    'my @a = (1,2,3); my @l = ($a[0], unshift @a, 9); print join(",", @l), "\n";',
    'my @a = (1,2,3); my @l = ($a[-1], push @a, 9); print join(",", @l), "\n";',
    'my @x = (1, 2); my $s = join ",", $x[0], do { unshift @x, 9; "d" }; print "$s\n";',
    'my @x = (1, 2); my @l = map { $_ } $x[0], do { unshift @x, 9; "d" }; print "@l\n";',
    'my @x = (1, 2); my @l = map { $_ } @x, do { push @x, 9; "d" }; print "@l\n";',
    'my @x = (1, 2); my @o; for my $e ($x[0]) { unshift @x, 9; push @o, $e } print "@o\n";';
# (a map over one array its body moves walks an AliasList, the scalars perl
# pushed: lowered, which the deparser does not render -- chalk's
# llvm-a-map-walks-the-scalars-it-pushed.t gives perl's answer)
{   my $f = file('my @a = (1,2,3); my @l = map { push @a, 9 if $_ == 1; $_ } @a; print "@l\n";');
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    unlike( $err, qr/GAP: /, 'a map over an array its body pushes onto is not refused' );
    like( wire_text($j), qr/"op"\s*:\s*"AliasList"/, '... it walks an AliasList' );
}
# (what moves no element it holds: lowered as before)
check( $_, 'same' ) for
    'my $x = [1]; my @l = map { $_ } @$x, do { push @$x, 9; "d" }; print "@l\n";',
    "my \@a = (1,2,3); $f print f(\$a[0], push \@a, 9), qq{\\n};",
    'my @a = (1,2,3); my @l = (@a, push @a, 9); print join(",", @l), "\n";',
    'my @a = (1,2,3); my @l = map { $_ } $a[0], do { push @a, 9; "d" }; print "@l\n";',
    'my @a = (1,2,3); my @l = ($a[0], shift @a); print join(",", @l), "\n";';
# (a folded range is a constant array no op moves -- u/uf80, ul18; SAME
# through chalk, which the deparser cannot render: not refused is the check)
{   my $f = file('sub c1 { my $x = shift; $x } my @l = map { scalar(my @t = c1($_)) } 1..3; print "@l\n";');
    qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    unlike( $err, qr/GAP: /, 'a map over a folded range whose body assigns an array is not refused' );
}
# (a sub's own @_ no other sub's code reaches -- `&f;` shares it, and says so:
# a body's call of code the walk cannot name moves none of it)
{   my $f = file('use v5.36; my sub c ($s) { "<$s>" } sub e { join ",", map { c($_) } @_ } print e(1, 2), "\n";');
    qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    unlike( $err, qr/GAP: /, 'a map over @_ whose body calls a lexical sub is not refused' );
}
done_testing;
