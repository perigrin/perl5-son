our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/ if $i; print "[$g]"; } print "|\n";
