# V3 one shape off: an assignment (or another op that returns its target) used as a value.
use strict; use warnings;
my $pre = 'my $x = 1; my $y = 5; my @a = (1, 2); my %h = (k => 1); sub f { join(",", map { $_ // "u" } @_) } ';
my @vals = (
  '(($x, $y) = ($y, $x))', '($x = 7)', '($x .= "a")', '($x += 2)', '(++$x)', '($x++)', '(--$x)', '($x *= 3)', '($x ||= 9)', '($x &&= 9)', '($x //= 9)',
  '(@a = (7, 8))', '(($x, @a) = (7, 8, 9))', '((my $z, $x) = (3, 4))', '(%h = (k => 7))', '($a[0] = 7)', '($h{k} = 7)', '(($a[0], $a[1]) = ($a[1], $a[0]))',
  '(@a[0, 1] = (7, 8))', '(@h{"k", "j"} = (7, 8))', '(($x, $y) = (7))', '(($x, undef, $y) = (7, 8, 9))', '(my ($p, $q) = ($y, $x))', '(($x) = ($y))',
  '(local $_ = $x)', '($x = $y = 8)', '(($x, $y) = ($x + 1, $y + 1))', '(chop(my $t = "ab"))', '($x =~ s/1/7/)', '($x =~ tr/1/7/)', '(($y, $x) = split(/,/, "7,8"))',
  '(push @a, 3)', '(($x, $y)[1, 0])', '(@a[1, 0])', '(($x, $y) = ($y, $x))[0]', '(scalar(($x, $y) = (7, 8, 9)))', '(($x = 7) + 1)', '(($x = 7) . "")', '(($x += 1) *= 2)', '(($x = 7) =~ s/7/8/r)',
  '(substr($x, 0, 1) = "z")', '(($x, $y) = ($y, $x), $x)', '((($x, $y) = (7, 8)) = (3, 4))',
);
my @cons = (
  'print f($x, VAL), "|$x $y @a\n";',
  'print f(VAL, $x), "|$x $y @a\n";',
  'print f($y, VAL, $y), "|$x $y @a\n";',
  'print f($a[0], VAL, $a[1]), "|$x $y @a\n";',
  'my $g = sub { join(",", @_) }; print $g->($x, VAL), "|$x $y @a\n";',
  'my @l = ($x, VAL); print "@l|$x $y @a\n";',
  'sub r { return ($x, VAL) } print join(",", r()), "|$x $y @a\n";',
  'print join(",", $x, VAL), "|$x $y @a\n";',
  'my @l; push @l, $x, VAL; print "@l|$x $y @a\n";',
  'for my $e ($x, VAL) { print "$e," } print "|$x $y @a\n";',
  '$_ .= "!" for VAL; print "|$x $y @a $h{k}\n";',
  'sub set { $_[0] = "S" } set(VAL); print "|$x $y @a $h{k}\n";',
  'sub setl { $_[-1] = "S" } setl(VAL); print "|$x $y @a $h{k}\n";',
  'my @m = map { $_ . "m" } VAL; print "@m|$x $y @a\n";',
  'my $n = () = VAL; print "$n|$x $y @a\n";',
  'my $v = VAL; print "$v|$x $y @a\n";',
  'my $t = [VAL]; print "@$t|$x $y @a\n";',
  'print "@{[ VAL ]}|$x $y @a\n";',
  'if (VAL) { print "t" } print "|$x $y @a\n";',
  'my $rf = \(VAL); print ref($rf), "|$x $y @a\n";',
);
for my $v (@vals) {
    for my $c (@cons) {
        (my $b = $c) =~ s/VAL/$v/g;
        print "$pre$b\n";
    }
}
