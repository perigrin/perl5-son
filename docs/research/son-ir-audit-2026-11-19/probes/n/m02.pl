"ab" =~ /(a)/; my $s = join(" ", $&, ("b" =~ /b/ ? 1 : 0)); print "$s\n";
