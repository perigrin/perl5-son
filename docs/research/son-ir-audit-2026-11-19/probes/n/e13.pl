my $x = 1; eval { $x = 2 }; $x = 3 if $@; print "$x\n";
