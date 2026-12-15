"ab" =~ /(a)/; my $s = join(",", $1, ("b" =~ /(b)/ ? 1 : 0)); print "$s\n";
