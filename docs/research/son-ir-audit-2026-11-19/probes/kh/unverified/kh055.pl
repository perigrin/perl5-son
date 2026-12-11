our $g = "abc"; my $i = 0; while ($i++ < 2) { substr($g, 0, 1, "Z"); print "[$g]"; } print "|\n";
