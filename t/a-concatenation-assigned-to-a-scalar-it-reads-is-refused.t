# ABOUTME: `$x = $x . E`, where $x lives in memory and E may write it, is refused by name: perl reads $x when the
# ABOUTME: concatenation runs, after E (audit 12, G1: n22 `ab` for perl's `zb`).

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
    [ 'n22, a call writes it',      q{our $x = "a"; sub f { $x = "z"; "b" } $x = $x . f(); print "$x\n";} ],
    [ 'x07, three operands',        q{our $x = "a"; sub f { $x = "z"; "b" } $x = $x . "-" . f(); print "$x\n";} ],
    [ 'y02, a my array element',    q{my @a = ("a"); sub f { $a[0] = "z"; "b" } $a[0] = $a[0] . f(); print "@a\n";} ],
    [ 'y05, an assignment, no call', q{our $x = "a"; $x = $x . ($x = "z"); print "$x\n";} ],
    [ 'y06, in a loop',             q{our $x = "a"; for my $i (1 .. 2) { $x = $x . ($x = "z$i") } print "$x\n";} ],
    [ 'y07, a hash element',        q{our %h = (k => "a"); sub f { $h{k} = "z"; "b" } $h{k} = $h{k} . f(); print "$h{k}\n";} ],
    [ 'z03, ++ on it',              q{our $x = "a"; $x = $x . "-" . $x++; print "$x\n";} ],
    # (audit 13 H1: a dereference destination, which the check could not name)
    [ 'd01, a deref, no call',      q{my $s = "a"; my $r = \$s; $$r = $$r . ($$r = "z"); print "$s\n";} ],
    [ 'd02, a deref, a call',       q{my $s = "a"; my $r = \$s; sub f { $s = "z"; "b" } $$r = $$r . f(); print "$s\n";} ],
    [ 'u09, a deref, ++',           q{my $s = "a"; my $r = \$s; $$r = $$r . ++$$r; print "$s\n";} ],
    [ 'a write through a deref',   q{our $x = "a"; my $r = \$x; $x = $x . ($$r = "z"); print "$x\n";} ],
    # (audit 13 H2: a tr bound to the destination)
    [ 'g31, tr on it',              q{our $x = "a"; $x = $x . ($x =~ tr/a/z/); print "$x\n";} ],
    [ 't01, tr on an element',      q{our @a = ("a"); $a[0] = $a[0] . ($a[0] =~ tr/a/z/); print "@a\n";} ],
    [ 't09, tr on a hash element',  q{our %h = (k => "a"); $h{k} = $h{k} . ($h{k} =~ tr/a/z/); print "$h{k}\n";} ],
) {
    my ( $name, $src ) = @$c;
    like gap($src), qr/concatenation assigned to a scalar it reads/, "$name: refused by name";
}

for my $c (
    [ 'a my destination',           q{our $x = "a"; sub f { $x = "z"; "b" } my $y = $x . f(); print "$y\n";} ],
    [ 'nothing writes it',          q{our $x = "a"; sub f { "b" } $x = $x . "-" . lc("C"); print "$x\n";} ],
    [ 'another scalar assigned',    q{our ($x, $y) = ("a", "b"); $y = $x . ($y = "c"); print "$y\n";} ],
    [ 'a my scalar',                q{my $x = "a"; sub f { "b" } $x = $x . f(); print "$x\n";} ],
    # .= puts the target first; perl appends to it after the operands run
    [ 'xxu59, an append',           q{our $x = 1; sub c { $x = 3; 2 } $x .= c() . $x; print "$x\n";} ],
) {
    my ( $name, $src ) = @$c;
    is gap($src), undef, "$name: lowered";
}

done_testing;
