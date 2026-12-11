our $g = "ab"; my $i = 0; while ($i++ < 2) { my @l = (sprintf("%s-%s", $g, $g .= "!")); print scalar(@l), "[@l]"; } print "|\n";
