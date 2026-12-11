# ABOUTME: A sort comparator (a block or a named sub) that may write `$a` or `$b` -- which perl aliases to the
# ABOUTME: elements -- is refused by name; one that only reads them is translated (audit 15, Y3).

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub producer_stderr ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $dir/p.pl 2>$dir/err >/dev/null);
    open $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

my $W = qr/GAP: a sort comparator that may write \$a or \$b/;

# ANY WRITE OF THE SLOT (_op_writes_key, as audit 14's), not a list of ops.
for my $c (
    [ 'kg309, .= under unless',  q{my @a = ('b', 'a'); my @s = sort { $a .= '.' unless $a =~ /\./; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kg346, ++',               q{my @a = (2, 1); my @s = sort { $a++; $a <=> $b } @a; print "[@a][@s]\n";} ],
    [ 'kg347, s/// on $b',       q{my @a = ('b', 'a'); my @s = sort { $b =~ s/$/./; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kg348, =',                q{my @a = ('b', 'a'); my @s = sort { my $r = $a cmp $b; $a = 'z'; $r } @a; print "[@a][@s]\n";} ],
    [ 'kg349, a named sub',      q{my @a = ('b', 'a'); sub byx { $a .= '.'; $a cmp $b } my @s = sort byx @a; print "[@a][@s]\n";} ],
    [ 'kg350, reverse sort',     q{my @a = ('b', 'a'); my @s = reverse sort { $a .= '.'; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kg351, our @a',           q{our @a = ('b', 'a'); my @s = sort { $a .= '.'; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kg352, in place',         q{my @a = ('b', 'a'); @a = sort { $a .= '.'; $a cmp $b } @a; print "[@a]\n";} ],
    [ 'kg353, s/// on $a',       q{my @a = ('bz', 'a'); my @s = sort { $a =~ s/z/Z/; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'tr on $a',                q{my @a = ('b', 'a'); my @s = sort { $a =~ tr/a-z/A-Z/; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'chop $b',                 q{my @a = ('bx', 'ax'); my @s = sort { chop $b; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'substr 4-arg on $a',      q{my @a = ('b', 'a'); my @s = sort { substr($a, 0, 0, 'Q'); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'a foreach aliasing $a',   q{my @a = ('b', 'a'); my @s = sort { $_ .= '.' for $a; $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'a sub writing $_[0]',     q{sub w { $_[0] .= '.' } my @a = ('b', 'a'); my @s = sort { w($a); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ '$main::a ||=',            q{my @a = ('', 'a'); my @s = sort { $main::a ||= 'z'; $a cmp $b } @a; print "[@a][@s]\n";} ],
) {
    my ( $name, $src ) = @$c;
    like producer_stderr($src), $W, "$name: refused by name";
}

# ONLY READ: translated as before.
for my $src (
    q{my @a = ('b', 'a'); my @s = sort { $a cmp $b } @a; print "[@s]\n";},
    q{my @a = (2, 1); my @s = sort { my $x = $a; $x++; $x <=> $b } @a; print "[@s]\n";},
    q{sub k { lc $_[0] } my @a = ('B', 'a'); my @s = sort { k($a) cmp k($b) } @a; print "[@s]\n";},
    q{my @a = ('b', 'a'); sub byn { $b cmp $a } my @s = sort byn @a; print "[@s]\n";},
    q{my @a = ([2], [1]); my @s = sort { $a->[0] <=> $b->[0] } @a; print scalar(@s), "\n";},
    q{my @a = ('b', 'a'); my $n = 0; my @s = sort { $n++; $a cmp $b } @a; print "[@s]\n";},
    q{my @a = ('b', 'a'); my @s = sort { sprintf("%s", $a) cmp $b } @a; print "[@s]\n";},
) {
    unlike producer_stderr($src), $W, "only read: $src";
}

done_testing;
