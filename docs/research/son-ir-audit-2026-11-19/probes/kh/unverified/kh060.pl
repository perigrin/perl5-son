our $g = "abc"; my $c = 1; for my $i (1, 2) { if ($c) { my @l = (substr($g, 0, 1, "Z")); print scalar(@l), "[@l][$g]"; } } print "|\n";
