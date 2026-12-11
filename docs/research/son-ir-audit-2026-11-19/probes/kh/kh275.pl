our $g = "aa"; eval { $g = "zz"; die "x\n" }; $g =~ s/z/y/; print "[$g]|\n";
