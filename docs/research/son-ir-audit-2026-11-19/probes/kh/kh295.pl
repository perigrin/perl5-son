our $g = "aa"; my $i = 0; until ($i++ >= 2) { $g =~ s/a/b/; print "[$g]"; } print "|\n";
