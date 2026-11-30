my $s = "aab"; $s =~ /a/g; for my $p (pos($s)) { print $p } print "\n";
