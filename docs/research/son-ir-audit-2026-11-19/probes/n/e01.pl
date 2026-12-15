our $x = 1; eval { $x = 2; die "d\n"; $x = 3 }; print "$x\n";
