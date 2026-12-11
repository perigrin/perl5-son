our $g = "abc"; my $c = 1; for my $i (1, 2) { if ($c) { substr($g, 0, 1, "Z"); print "[$g]"; } } print "|\n";
