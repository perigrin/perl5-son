my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(grep { $_ .= "x" } @a)); print "$s @a\n";
