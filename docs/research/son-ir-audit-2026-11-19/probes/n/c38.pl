our @a = (1); push @a, $a[0] . ($a[0] = 5); print "@a\n";
