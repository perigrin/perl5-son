our $g = "ab"; my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; print "|\n";
