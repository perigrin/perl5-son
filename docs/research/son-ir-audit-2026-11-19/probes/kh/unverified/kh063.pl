our $g = "abc"; my @o = map { my @l = (substr($g, 0, 1, "Z")); print scalar(@l), "[@l][$g]"; 0 } 1, 2; print "|\n";
