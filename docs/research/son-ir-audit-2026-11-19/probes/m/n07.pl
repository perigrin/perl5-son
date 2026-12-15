my @a = (1, 2); for (@a) { my $s = sprintf("%s %s", $a[0], ($_ = 9)); print "$s\n"; last }
