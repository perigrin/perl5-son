my @a = (1, 2); my $s = join(",", @a, ($a[1] = 8)); print "$s\n";
