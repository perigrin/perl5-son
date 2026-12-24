# ABOUTME: A sort comparator block that calls a sub which may write $a or $b is refused by name: $a and $b
# ABOUTME: alias the elements, and the callee's write was lost (audit 16, class C: kh319 `[b a]` for perl's `[b. a]`).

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
    [ 'kh319, the callee writes $a', q{my @a = ('b', 'a'); sub bump { $a .= '.' } my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kh320, the callee writes $b', q{my @a = ('b', 'a'); sub bumpb { $b .= '.'; 0 } my @s = sort { bumpb() || $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kh396, as $::a',              q{our ($x, $y); sub bump { $::a .= "." } my @a = ("b", "a"); my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kh397, through a second sub', q{my @a = ("b", "a"); sub inner { $a .= "." } sub outer { inner() } my @s = sort { outer(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kh399, chop',                 q{my @a = ("bb", "a"); sub cut { chop $a if length $a > 1 } my @s = sort { cut(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'kh400, a code value',         q{my @a = ("b", "a"); my $f = sub { $a .= "." }; my @s = sort { $f->(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    # (audit 11, F3: the callee hands $a or $b on to a writer of $_[0])
    [ 'c1, handed to a writer',      q{my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($a) } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'c9, $b handed on',            q{my @a = (3, 1, 2); sub g { $_[0]++ } sub f { g($b); 0 } my @s = sort { f() || $a <=> $b } @a; print "[@a][@s]\n";} ],
    [ 'c12, to a method',            q{package P; sub new { bless {}, shift } sub t { $_[1] .= "."; 0 } package main; my $o = P->new; sub f { $o->t($a) } my @a = ("b", "a"); my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    # (audit 12, G2: a sort outside package main uses that package's $a and $b)
    [ 'x22, in package P',         q{package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'n28, P handed to a writer',  q{package P; my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($P::a) } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";} ],
    [ 'y15, a package block in main', q{my @a = ("b", "a"); my @s; { package P; sub f { $a .= "." } @s = sort { f(); $a cmp $b } @a } print "[@a][@s]\n";} ],
    [ 'y16, a package inside a sub', q{sub srt { package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; "[@a][@s]" } print srt(), "\n";} ],
) {
    my ( $name, $src ) = @$c;
    like gap($src), qr/sort comparator block that calls a sub which may write \$a or \$b/, "$name: refused by name";
}

# and where nothing writes them, the block is lowered
for my $c (
    [ 'a builtin',             q{my @a = ('b', 'a'); my @s = sort { lc($a) cmp lc($b) } @a; print "[@s]\n";} ],
    [ 'a sub that only reads', q{my @a = ('b', 'a'); sub key { $_[0] } my @s = sort { key($a) cmp key($b) } @a; print "[@s]\n";} ],
    [ 'handed to a reader',    q{my @a = ('b', 'a'); sub g { lc $_[0] } sub f { g($a) } my @s = sort { f(); $a cmp $b } @a; print "[@s]\n";} ],
    [ 'a method of each',      q{package O; sub v { $_[0]{v} } package main; my @a = map { bless { v => $_ }, 'O' } 'b', 'a'; my @s = sort { $a->v cmp $b->v } @a; print join(",", map { $_->v } @s), "\n";} ],
) {
    my ( $name, $src ) = @$c;
    is gap($src), undef, "$name: lowered";
}

done_testing;
