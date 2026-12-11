our $g = "aa"; eval '$g = "zz"'; print "[$g]"; $g =~ s/z/y/; print "[$g]\n";
