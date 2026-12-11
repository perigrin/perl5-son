$main::g = "aa"; for my $i (1, 2) { $main::g =~ s/a/b/; print "[$main::g]"; } print "|\n";
