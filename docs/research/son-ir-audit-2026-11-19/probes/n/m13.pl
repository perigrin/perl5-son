"ab" =~ /a/p; my $s = sprintf("%s %s", ${^MATCH}, ("b" =~ /b/p ? 1 : 0)); print "$s\n";
