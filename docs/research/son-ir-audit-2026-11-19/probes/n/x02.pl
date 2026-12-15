our @a = (1, 2); sub f { $a[0] = 9; "x" } my @b = (@a, f()); print "@b\n";
