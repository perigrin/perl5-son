our @a = (1, 2); sub f { @a = (7); "x" } my $s = join(",", @a, f()); print "$s\n";
