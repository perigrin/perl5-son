our @a = (1, 2); my $s = join(",", @a[0, 1], ($a[0] = 9)); print "$s\n";
