my @a = (1); eval { push @a, 2; die "d\n" }; print "@a\n";
