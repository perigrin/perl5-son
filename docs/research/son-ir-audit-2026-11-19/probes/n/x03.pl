our @a = (1, 2); sub f { $a[0] = 9; "x" } my $s = join(",", @a, f()); print "$s\n";
