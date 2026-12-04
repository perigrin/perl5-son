# V9 one shape off: the value of ++ and -- on every kind of place and start value, in every position.
use strict; use warnings;
my @places = (
  ['my $x;', '$x'], ['my $x = 1;', '$x'], ['my $x = "a";', '$x'], ['my $x = "Az";', '$x'], ['my $x = "zz";', '$x'], ['my $x = "a9";', '$x'], ['my $x = "9z";', '$x'], ['my $x = 1.5;', '$x'], ['my $x = -1;', '$x'],
  ['my $x = "";', '$x'], ['my $x = "0";', '$x'], ['my $x = " 3";', '$x'], ['my $x = "3 ";', '$x'], ['my $x = "0x10";', '$x'], ['my $x = "1e2";', '$x'], ['my $x = 9223372036854775807;', '$x'], ['my $x = -9223372036854775808;', '$x'],
  ['my $x = "inf";', '$x'], ['my $x = "ab-c";', '$x'], ['my $x = "Zz";', '$x'], ['my $x = "zZ9";', '$x'], ['my $x = undef;', '$x'], ['my $x = [];', '$x'], ['my $x = !1;', '$x'], ['my $x = !0;', '$x'],
  ['our $x;', '$x'], ['our $x = 1;', '$x'], ['my @x;', '$x[2]'], ['my @x = (1);', '$x[0]'], ['my %x;', '$x{k}'], ['my %x = (k => "a");', '$x{k}'], ['my $r = \my $x;', '$$r'], ['my $x = {};', '$x->{k}'], ['my $x = [];', '$x->[1]'],
  ['my $x = {};', '$x->{a}{b}'], ['my @x;', '$x[0][0]'], ['our @x;', '$x[1]'], ['our %x;', '$x{k}'], ['our $x = 1;', 'local $x'], ['our $x; local $x;', '$x'], ['my %x = (k => 1); local $x{k};', '$x{k}'],
);
my @uses = (
  'my $v = P++; print defined $v ? "[$v]" : "u", defined X ? "[" . X . "]" : "u", "\n";',
  'my $v = P--; print defined $v ? "[$v]" : "u", defined X ? "[" . X . "]" : "u", "\n";',
  'my $v = ++P; print defined $v ? "[$v]" : "u", defined X ? "[" . X . "]" : "u", "\n";',
  'my $v = --P; print defined $v ? "[$v]" : "u", defined X ? "[" . X . "]" : "u", "\n";',
  'sub f { join ",", map { $_ // "u" } @_ } print f(P++, X), "\n";',
  'sub f { join ",", map { $_ // "u" } @_ } print f(X, P++), "\n";',
  'sub f { join ",", map { $_ // "u" } @_ } print f(P++, P++), "\n";',
  'sub f { join ",", map { $_ // "u" } @_ } print f(++P, ++P), "\n";',
  'sub f { join ",", map { $_ // "u" } @_ } print f(P--, P--), "\n";',
  'my @l = (P++, P++, X); print join(",", map { $_ // "u" } @l), "\n";',
  'print "<", (P++ // "u"), ">\n";',
  'print "<", (P-- // "u"), ">\n";',
  'my $s = "v=" . P++ . ";"; print "$s\n";',
  'my $n = P++ + 10; print "$n\n";',
  'P++ for 1 .. 3; print X // "u", "\n";',
  'P-- for 1 .. 3; print X // "u", "\n";',
  'P += 1; print X // "u", "\n";',
  'P -= 1; print X // "u", "\n";',
  'P .= "x"; print X // "u", "\n";',
  'my $v = (P++, P++)[0]; print $v // "u", "\n";',
  'print P++ ? "t" : "f", P++ ? "t" : "f", "\n";',
  'if (P++) { print "t\n" } else { print "f\n" }',
);
for my $p (@places) {
    my ($pre, $pl) = @$p;
    (my $x = $pl) =~ s/^local //;
    for my $u (@uses) {
        my $b = $u; $b =~ s/P/$pl/g; $b =~ s/X/$x/g;
        print "$pre $b\n";
    }
}
