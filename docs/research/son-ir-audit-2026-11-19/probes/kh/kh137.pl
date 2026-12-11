our $g = "aa"; my $c = 1; for my $i (1, 2) { if ($c) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } } print "|\n";
