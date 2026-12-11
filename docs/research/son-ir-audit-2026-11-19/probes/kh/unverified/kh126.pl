our $g = "ab"; my @o = map { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; 0 } 1, 2; print "|\n";
