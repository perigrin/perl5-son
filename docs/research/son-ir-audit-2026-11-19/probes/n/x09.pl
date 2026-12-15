our ($x, $y) = ("a", "b"); my $s = join(",", ($x, $y) = ($y, $x), $x); print "$s\n";
