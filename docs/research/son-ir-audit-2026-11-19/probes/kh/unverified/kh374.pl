our $g = "aa"; substr($g, 0, 1, "z"); print "[$g]"; $g =~ s/z/y/; print "[$g]\n";
