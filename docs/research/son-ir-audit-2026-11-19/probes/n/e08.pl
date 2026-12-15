our @a = (1, 2); eval { $a[0] = 9; die "x\n" if $a[0] > 5; $a[1] = 9 }; print "@a\n";
