# ABOUTME: `sort { return $a <=> $b } @l`: perl gives a sort block's `return` no exit op. The walk asked that op its
# ABOUTME: name, and B::SoN refused the program with an internal error.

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

for my $block (
    'return $a <=> $b',
    'return $b <=> $a',
    'my $k = $b <=> $a; return $k',
    'return -1 if $a < $b; return $a > $b',
    'return (0, $b <=> $a)',
    'return ($n++, (0, $b <=> $a))',
    'if ($a < $b) { return 1 } return -1',
) {
    my $src = qq{my \$n = 0; my \@s = sort { $block } 3, 1, 2; print "\@s|\$n\\n";};
    my $f   = file_of($src);
    my $w   = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$f.err) ) };
    ok $w, "sort { $block }: a wire" or do { diag scalar qx(cat $f.err); next };
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w);
    ok defined $out, '...the deparser renders' or do { diag $d->gap; next };
    is run_perl($out), run_perl($src), '...what perl gives' or diag $out;
}

done_testing;
