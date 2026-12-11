our $g = "abc"; my $i = 0; while ($i++ < 2) { my @l = (substr($g, 0, 1, "Z")); print scalar(@l), "[@l][$g]"; } print "|\n";
