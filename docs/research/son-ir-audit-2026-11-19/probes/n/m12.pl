"ab" =~ /(a)/; my $s = sprintf("%s %s", $^N, ("b" =~ /(b)/ ? 1 : 0)); print "$s\n";
