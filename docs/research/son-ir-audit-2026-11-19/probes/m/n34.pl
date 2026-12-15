my @a = (1, 2, 3); my @r = map { $a[0] = 9; $_ } @a; print "@r\n";
