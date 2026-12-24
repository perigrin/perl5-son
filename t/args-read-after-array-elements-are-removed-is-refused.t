# ABOUTME: A sub that reads @_ after it (or a sub it calls) removes elements from an array is refused by name: perl's
# ABOUTME: @_ does not own its elements, so a removed one reads undef (audit 16, class E: ya57 `21 2` for `2 2`).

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
    [ 'ya57, shift',      q{my @a=(1,2); sub f { my $n=scalar @_; shift @a; "$n@_" } print f(@a), "\n";} ],
    [ 'pop',              q{my @a=(1,2); sub f { pop @a; "[@_]" } print f(@a), "\n";} ],
    [ 'a list assignment', q{my @a=(1,2); sub f { @a = (5); "[@_]" } print f(@a), "\n";} ],
    [ 'undef',            q{my @a=(1,2); sub f { undef @a; "[@_]" } print f(@a), "\n";} ],
    [ 'a callee shifts',  q{my @a=(1,2); sub f2 { shift @a } sub f { f2(); "[@_]" } print f(@a), "\n";} ],
    [ 'an element',       q{my @a=(1,2); sub f { shift @a; $_[0] // "u" } print f(@a), "\n";} ],
    [ 'the element shift drops',  q{my @a=(1,2); sub f { shift @a; $_[0] // "u" } print f($a[0]),"\n";} ],
    [ 'two shifts reach it',      q{my @a=(1,2,3); sub f { shift @a; shift @a; $_[0] // "u" } print f($a[1]),"\n";} ],
    [ 'shifts in a loop',         q{my @a=(1,2,3); sub f { shift @a for 1..2; $_[0] // "u" } print f($a[1]),"\n";} ],
    [ 'pop of a later element',   q{my @a=(1,2); sub f { pop @a; $_[0] // "u" } print f($a[1]),"\n";} ],
    [ 'cleared',                  q{my @a=(1,2); sub f { @a=(); $_[0] // "u" } print f($a[1]),"\n";} ],
    [ 'a deref passed whole', q{our $r = [1, 2]; sub f { shift @$r; "[@_]" } print f(@$r), "\n";} ],
) {
    my ( $name, $src ) = @$c;
    like gap($src), qr/reads \@_ after elements may have been removed from an array/, "$name: refused by name";
}

for my $c (
    [ 'a copy of the array',     q{my @a=(1,2); sub f { my @b = @a; "[@_]" } print f(@a), "\n";} ],
    [ '@_ read before',          q{my @a=(1,2); sub f { my @x = @_; shift @a; "[@x]" } print f(@a), "\n";} ],
    [ 'shifting @_ itself',      q{sub f { my $x = shift; "$x[@_]" } print f(1, 2), "\n";} ],
    [ 'a call, nothing removed', q{sub g { 1 } sub f { g(); "[@_]" } print f(1, 2), "\n";} ],
    [ 'alc12, a shift before a later element', q{my @a=(1,2); sub f { shift @a; $_[0] } print f($a[1]),"\n";} ],
    [ 'vvr43, a store through it',             q{my @a = (1,2,3); sub md { shift @a; $_[0] = 9 } md($a[1]); print "@a\n";} ],
    [ 'a package array',                       q{our @a=(1,2,3); sub f { shift @a; shift @a; $_[0] } print f($a[2]),"\n";} ],
    [ 'the program removes, no sub does', q{sub f { my ($p) = @_; h2(); "$p$_[0]" } sub h2 { $main::a[0] = 9 } our @a = (1); print f($a[0]), "\n";} ],
    [ 'a callee grows and stores',        q{sub f { h2(); my ($p) = @_; $p } sub h2 { push @main::a, 5; $main::a[0] = 3 } our @a = (1); print f($a[0]), scalar(@a), "\n";} ],
    [ 'a slice assignment',  q{my @x = (1, 2); my $g = sub { @x[0, 1] = (8, 9); my @c = @_; join ",", @c }; print $g->($x[0]), "\n";} ],
    [ '@_ handed on',        q{my @a = (1, 2); sub g { shift @a; "[@_]" } sub f { g(@_) } print f(@a), "\n";} ],
    [ 'a map alias passed',  q{my @a = (1, 2); sub f { shift @a; "[@_]" } print join(",", map { f($_) } @a), "\n";} ],
) {
    my ( $name, $src ) = @$c;
    is gap($src), undef, "$name: lowered";
}

done_testing;
