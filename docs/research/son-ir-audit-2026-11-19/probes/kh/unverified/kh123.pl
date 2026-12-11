our $g = "ab"; my $c = 1; for my $i (1, 2) { if ($c) { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; } } print "|\n";
