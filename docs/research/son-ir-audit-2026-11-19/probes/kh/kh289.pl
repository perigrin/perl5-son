package P; our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "|\n";
