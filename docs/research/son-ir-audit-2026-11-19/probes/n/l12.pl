our $x = 1; eval { local $x = 2; die "x\n" }; print "$x $@";
