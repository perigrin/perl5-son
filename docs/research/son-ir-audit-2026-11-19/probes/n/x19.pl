our @a = (1); sub f { $a[0] = 5; 0 } my $y = $a[0] + f(); print "$y\n";
