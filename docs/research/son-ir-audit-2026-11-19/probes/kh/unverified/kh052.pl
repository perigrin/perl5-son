our $g = "abc"; for my $i (1, 2) { substr($g, 0, 1, "Z"); print "[$g]"; } print "|\n";
