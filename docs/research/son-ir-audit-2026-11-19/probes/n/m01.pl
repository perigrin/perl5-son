"ab" =~ /a/; my $s = sprintf("%s %s", $&, ("b" =~ /b/ ? 1 : 0)); print "$s\n";
