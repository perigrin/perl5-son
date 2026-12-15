my @a; eval { push @a, 1; die "d\n"; push @a, 2 }; print "@a\n";
