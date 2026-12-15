our $x = 0; eval { $x = 1; die "d\n" } or $x += 10; print "$x\n";
