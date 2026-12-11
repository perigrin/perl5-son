$_ = "aa"; for my $i (1, 2) { s/a/b/; print "[$_]"; } print "|\n";
