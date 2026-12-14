# ABOUTME: A package scalar passed to sprintf and written by a later argument of the same call is refused by name:
# ABOUTME: perl passes the scalar itself, so sprintf sees the write (audit 16, class D: kh120, yp158 `1 1` for `2 1`).

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub gap ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $dir/p.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> };
    return $err =~ /\b(GAP: .*)$/m ? $1 : undef;
}

for my $c (
    [ 'kh120, %s and .=',        q{our $g = "ab"; my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; print "|\n";} ],
    [ 'kh122, in a loop',        q{our $g = "ab"; for my $i (1, 2) { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'yp158, %s and ++',        q{our $g=1; my $s = sprintf("%s %s", $g, $g++); print "$s\n";} ],
    [ '%d and ++',               q{our $g = 1; my $s = sprintf("%d-%d", $g, $g++); print "$s\n";} ],
) {
    my ( $name, $src ) = @$c;
    like gap($src), qr/sprintf argument a later argument of the same call writes/, "$name: refused by name";
}

for my $c (
    [ 'another scalar written',  q{our ($g, $h) = ("ab", "x"); my $s = sprintf("%s-%s", $g, $h .= "!"); print "$s\n";} ],
    [ 'the topic, read only',    q{for (1, 2) { print sprintf("<%s>", $_) } print "\n";} ],
    [ 'kg079, printf of it twice, a store after', q{my @a = ('ab', 'cd'); my @r = map { printf "<%s|%s>", $_, $_; $_ .= '!'; $_ } @a; print "[@r][@a]\n";} ],
    [ 'sprintf of it twice',     q{our $g = 1; my $s = sprintf("%s %s", $g, $g); print "$s\n";} ],
    [ 'written before the call', q{our $g = 1; $g++; my $s = sprintf("%d", $g); print "$s\n";} ],
) {
    my ( $name, $src ) = @$c;
    is gap($src), undef, "$name: lowered";
}

done_testing;
