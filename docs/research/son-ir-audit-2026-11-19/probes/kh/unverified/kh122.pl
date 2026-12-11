our $g = "ab"; for my $i (1, 2) { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; } print "|\n";
