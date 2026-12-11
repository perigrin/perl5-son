our $g = "abc"; my @l = (substr($g, 0, 1, "Z")); print scalar(@l), "[@l][$g]"; print "|\n";
