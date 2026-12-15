my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(map { $_++ } @a)); print "$s @a\n";
