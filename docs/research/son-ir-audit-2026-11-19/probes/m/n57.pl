my $x = 1; eval { $x = 2; die "d\n" }; print "$x $@";
