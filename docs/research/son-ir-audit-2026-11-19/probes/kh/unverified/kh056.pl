our $g = "abc"; my @o = map { substr($g, 0, 1, "Z"); print "[$g]"; 0 } 1, 2; print "|\n";
