our $g = "aa"; my $c = 1; if ($c) { for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } } print "|\n";
