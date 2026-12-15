"ab" =~ /(a)/; my $s = sprintf("%s %s", $&, scalar("b" =~ /b/)); print "$s\n";
