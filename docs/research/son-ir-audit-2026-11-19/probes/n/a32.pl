our @a = (1, 2); sub f { $a[1] = 7; 0 } my @b = map { $_ + f() } @a; print "@b\n";
