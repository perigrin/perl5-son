my @a = (1, 2); my $s = sprintf("%s %s", $a[0], (map { $_++ } @a)); print "$s @a\n";
