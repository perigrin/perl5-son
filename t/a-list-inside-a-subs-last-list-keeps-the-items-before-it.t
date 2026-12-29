# ABOUTME: `return (3, (($x, $y) = (7, 8), 9))` keeps its inner list as an op of its own. The walk took one value per
# ABOUTME: item of the outer list, so the 3 was lost: every value of the inner list is an item.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub file_of ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return $f;
}

sub run_perl ($src) { my $f = file_of($src); return scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

my $vars = 'my $x = 1; my $y = 5; my @l = (4, 5, 6); ';
my $ask  = ' my @r = r(); print "@r|$x $y"; my $n = r(); print "|$n\n";';
for my $body (
    'return (3, (($x, $y) = (7, 8), 9))',
    '(3, (($x, $y) = (7, 8), 9))',
    'return (3, 4, (($x, $y) = (7, 8), 9, 10))',
    'return ($x, (($x, $y) = ($y, $x), $x))',
    'return (3, (2, (($x, $y) = (7, 8), 9)), 11)',
    'return (3, (($x, $y) = (7, 8), @l))',
    'return ((($x, $y) = (7, 8), 9), 3)',
    'my $k = 2; $k++; return ($k, (($x, $y) = (7, 8), 9))',
    'return (3, (($x, $y) = (7, 8), 9)) if $x; 2',
    'return (3, ($x, $y, (($x, $y) = (7, 8))), 4)',
    'return (3, ()) if $x; 2',
    'return (@l, ()) if $x; 2',
    'return (3, @l) if $x; 2',
    'my @k = (1, (($x, $y) = (7, 8), 9)); return (scalar(@k), (($x) = (4), 5))',
    'if ($x) { return (3, (($x, $y) = (7, 8), 9)) } 2',
) {
    my $src = "${vars}sub r { $body }$ask";
    my $f   = file_of($src);
    my $w   = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null) ) };
    my $d   = SoN::Deparse->new;
    my $out = $w && $d->render($w);
    ok defined $out, "$body: a wire the deparser renders" or do { diag $w ? $d->gap : 'no wire'; next };
    is run_perl($out), run_perl($src), "$body: what perl returns";
}

# A LAST ITEM `()` is no value to a list caller, and undef to a scalar one: perl prints nothing for
# `my $n = r()` here. (The deparser writes no scalar reading of a plain return, so the wire is asked.)
for my $body (
    'return (3, ())',
    'return (3, 4, ())',
    '(3, ())',
    'return (3, (4, 5, ()))',
    'return (3, (($x, $y) = (7, 8), ()))',
    'return (@l, ()) if $x; 2',
) {
    my $f = file_of("${vars}sub r { $body }$ask");
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null) );
    my %by = map { $_->{id} => $_ } $w->{methods}{'main::r'}{nodes}->@*;
    my ($ret) = grep { $_->{op} eq 'Return' } values %by;
    my @one = $by{ $ret->{inputs}[1] // 'none' } // ();
    @one = map { $by{$_} } $one[0]{inputs}->@* if @one && $one[0]{op} eq 'Phi';
    ok scalar( grep { $_->{op} eq 'Constant' && !defined $_->{fields}{value} } @one ), "$body: undef to a scalar caller";
}

done_testing;
