our $g = "aa"; for my $i (1, 2) { $g =~ s/(a)/uc $1/e; print "[$g]"; } print "|\n";
