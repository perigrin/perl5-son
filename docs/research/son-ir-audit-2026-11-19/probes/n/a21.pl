my @a = (1, 2, 3); my $sum = 0; for (@a) { $sum += $_; $_ = 0 } print "$sum @a\n";
