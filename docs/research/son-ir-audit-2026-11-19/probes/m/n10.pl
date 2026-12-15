"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, ("b" =~ /(b)/ ? 1 : 0)); print "$s\n";
