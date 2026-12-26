# ABOUTME: `||=`, `//=` and `&&=` into a package scalar (`our $v ||= 0`) read it, and store only where the test says so:
# ABOUTME: the right side runs on that arm alone, and the value is the variable's after it. The emission runs as perl does.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();
use SoN::Deparse;

my $dir = File::Temp->newdir;
my sub put ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h; return "$dir/$name" }
for my $src (
    'our $v ||= 3; our $u = 4; $u ||= 5; print "$v $u"',
    'our $v //= 3; our $u = 0; $u //= 5; print "$v $u"',
    'our $v &&= 3; our $u = 4; $u &&= 5; print defined $v ? "d" : "u", " $u"',
    'our $n = 0; sub two { $n++; 2 } our $v = 1; $v ||= two(); our $w ||= two(); print "$v $w $n"',
    'our $v; my $x = ($v ||= 7) + 1; print "$v $x"',
    'our $v; sub f { $v //= 6; $v } print f(), f(), $v',
    'our $s = 0; for my $i (0 .. 3) { $s ||= $i } print $s',
    'our $v; if (@ARGV == 0) { $v ||= "in" } print $v',
    '$X::v ||= 2; $X::v &&= 9; print $X::v',
) {
    my $f = put('p.pl', "use v5.42; no strict 'vars'; no warnings; $src;\n");
    my $w = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err) ) };
    my $d = SoN::Deparse->new;
    my $out = $w && $d->render($w);
    if ( !defined $out ) { fail $src; diag $d->gap // 'no wire'; diag qx(head -3 $dir/err); next }
    is scalar( qx($^X @{[ put('e.pl', $out) ]} 2>&1) ), scalar( qx($^X $f 2>&1) ), $src or diag $out;
}
done_testing;
