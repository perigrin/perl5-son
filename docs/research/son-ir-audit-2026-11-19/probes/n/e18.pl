my $x = 1; eval { die "d\n" if ($x = 4) > 3 }; print "$x\n";
