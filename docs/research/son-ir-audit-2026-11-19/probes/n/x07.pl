our @a = (1, 2); my $s = join(",", @a, (@a = (5))); print "$s\n";
