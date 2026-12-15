my @a = (1, 2); eval { @a = (3, die "x\n") }; print "@a\n";
