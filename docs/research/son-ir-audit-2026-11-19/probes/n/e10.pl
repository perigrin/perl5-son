my $x = 0; eval { eval { $x = 1; die "in\n" }; $x .= "b"; die "out\n" }; print "$x $@";
