my ($x, $y, $s, @a) = (4, 0, "abc"); my @l = (($y = unshift @a, 1), $y = 5); print "@l\n";
