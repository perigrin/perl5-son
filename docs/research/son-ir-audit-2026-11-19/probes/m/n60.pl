my $n = 0; for (1 .. 3) { eval { $n++; die "x\n" if $_ == 2; $n += 10 } } print "$n\n";
