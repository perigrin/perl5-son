# ABOUTME: A package scalar passed to sprintf and written by a later argument of the same call is refused by name:
# ABOUTME: perl passes the scalar itself, so sprintf sees the write (audit 16, class D: kh120, yp158 `1 1` for `2 1`).

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub gap ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> };
    return $err =~ /\b(GAP: .*)$/m ? $1 : undef;
}

for my $c (
    [ 'kh120, %s and .=',        q{our $g = "ab"; my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; print "|\n";} ],
    [ 'kh122, in a loop',        q{our $g = "ab"; for my $i (1, 2) { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'yp158, %s and ++',        q{our $g=1; my $s = sprintf("%s %s", $g, $g++); print "$s\n";} ],
    [ '%d and ++',               q{our $g = 1; my $s = sprintf("%d-%d", $g, $g++); print "$s\n";} ],
    # (audit 11, F2: the writer a call, the topic's s///, a branch; the argument an element)
    [ 'd10, a call writes it',   q{our $g = $ENV{CHALK_NO_SUCH} // 1; sub w { $g = 9; return 5 } my $s = sprintf("%s %s", $g, scalar(w())); print "$s\n";} ],
    [ 'g5, a method writes it',  q{package P; sub new { bless { n => 1 }, shift } sub bump { $main::g = 9; 5 } package main; our $g = 1; my $o = P->new; my $s = sprintf("%s %s", $g, scalar($o->bump)); print "$s\n";} ],
    [ 'd30, s/// on the topic',  q{local $_ = "ab"; my $s = sprintf("%s %s", $_, (s/a/z/)); print "$s\n";} ],
    [ 'g7, tr in a foreach',     q{my @a = ("ab"); for (@a) { my $s = sprintf("%s %s", $_, scalar(tr/a/z/)); print "$s\n"; }} ],
    [ 'd17, in a branch',        q{our $g = $ENV{CHALK_NO_SUCH} // 1; my $c = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $g, ($c ? $g++ : 0)); print "$s\n";} ],
    [ 'd31, a package hash element', q{our %h = (k => 1); my $s = sprintf("%s %s", $h{k}, $h{k}++); print "$s\n";} ],
    [ 'd32, a my array element', q{my @a = (1); my $s = sprintf("%s %s", $a[0], $a[0]++); print "$s\n";} ],
    [ 'g10, an element assigned', q{my @a = (1, 2); my $s = sprintf("%s %s", $a[1], ($a[1] = 7)); print "$s\n";} ],
    [ 'g11, through a reference', q{my $r = { k => 1 }; my $s = sprintf("%s %s", $r->{k}, $r->{k}++); print "$s\n";} ],
    # (audit 12, G3: an element written through $_ by a later map or grep; $1 changed by a later match)
    [ 'n06, map writes an element', q{my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(map { $_++ } @a)); print "$s @a\n";} ],
    [ 'x16, grep writes an element', q{my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(grep { $_ .= "x" } @a)); print "$s @a\n";} ],
    [ 'n10, a later match, $1',     q{"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, ("b" =~ /(b)/ ? 1 : 0)); print "$s\n";} ],
    [ 'x15, a later match in scalar', q{"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, scalar("b" =~ /(b)/)); print "$s\n";} ],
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
    [ 'd25, a my scalar',        q{my $x = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $x, ($x = 7)); print "$s\n";} ],
    [ 'g3, a my scalar in a branch', q{my $x = $ENV{CHALK_NO_SUCH} // 1; my $c = $ENV{CHALK_NO_SUCH} // 1; my $s = sprintf("%s %s", $x, ($c ? $x++ : 0)); print "$s\n";} ],
    [ 'elements, none written',  q{our %h = (k => 1); my @a = (2); my $s = sprintf("%s %s", $h{k}, $a[0]); print "$s\n";} ],
    [ 'a call, no scalar passed', q{sub w { 5 } my $x = 1; my $s = sprintf("%s %s", $x, scalar(w())); print "$s\n";} ],
    # (printf: chalk reads its list by alias when it runs, so these are lowered)
    [ 'ttrs148, printf, a call writes an element', q{my @x = (1, 2); sub c { $x[1] = 9; "c" } printf("%s-%s\n", $x[1], c());} ],
    [ 'printf, an element assigned', q{my @a = (1, 2); printf("%s %s\n", $a[1], ($a[1] = 7));} ],
    [ 'printf, a call writes it', q{our $g = 1; sub c { $g = 9; "c" } printf("%s-%s\n", $g, c());} ],
    [ 'printf, s/// on the topic', q{$_ = "ab"; printf("%s %s\n", $_, s/a/X/);} ],
) {
    my ( $name, $src ) = @$c;
    is gap($src), undef, "$name: lowered";
}

done_testing;
