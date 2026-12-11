our $g = "abc"; my $c = 1; if ($c) { for my $i (1, 2) { my @l = (substr($g, 0, 1, "Z")); print scalar(@l), "[@l][$g]"; } } print "|\n";
