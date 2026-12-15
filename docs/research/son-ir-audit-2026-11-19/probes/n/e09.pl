my $n = 0; for my $i (1 .. 3) { eval { $n += $i; die "s\n" if $i == 2; $n += 100 } } print "$n\n";
