"ab" =~ /(a)/; sub m2 { "b" =~ /(b)/; 1 } my $s = sprintf("%s %s", $1, m2()); print "$s\n";
