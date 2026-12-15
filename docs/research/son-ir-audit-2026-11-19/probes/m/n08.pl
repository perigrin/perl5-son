my @a = (1, 2); for (@a) { my $s = sprintf("%s %s", $_, ($a[0] = 9)); print "$s\n"; last }
