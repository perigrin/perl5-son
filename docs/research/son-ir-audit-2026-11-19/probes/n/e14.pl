my @a; eval { for (1 .. 5) { push @a, $_; die "x\n" if $_ == 3 } }; print "@a\n";
