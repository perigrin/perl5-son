our $g = "aa"; my @o = map { $g =~ s/a/b/; $g } 1, 2; print "[@o]|\n";
