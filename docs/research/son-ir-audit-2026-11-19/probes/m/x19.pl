our @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(map { $_ *= 3 } @a)); print "$s\n";
