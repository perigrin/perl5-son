"ab" =~ /(?<n>a)/; my $s = sprintf("%s %s", $+{n}, ("b" =~ /(?<n>b)/ ? 1 : 0)); print "$s\n";
