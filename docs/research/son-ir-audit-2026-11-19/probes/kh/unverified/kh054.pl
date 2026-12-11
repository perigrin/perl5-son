our $g = "abc"; my $c = 1; if ($c) { for my $i (1, 2) { substr($g, 0, 1, "Z"); print "[$g]"; } } print "|\n";
