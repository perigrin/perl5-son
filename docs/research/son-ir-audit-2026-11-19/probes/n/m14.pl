my $s = "aXb"; $s =~ /X/; my $t = $' . ($s =~ /a/ ? 1 : 0); print "$t\n";
