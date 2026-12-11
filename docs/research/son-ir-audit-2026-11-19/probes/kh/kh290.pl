our $g = "aa"; for my $i (1, 2) { my $m = ($g =~ /^b/) ? 1 : 0; $g =~ s/a/b/; print "[$m$g]"; } print "|\n";
