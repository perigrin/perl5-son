"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, scalar("b" =~ /(b)/)); print "$s\n";
