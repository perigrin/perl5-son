"ab" =~ /(a)(b)/; my $s = sprintf("%s %s", $+, ("c" =~ /(c)/ ? 1 : 0)); print "$s\n";
