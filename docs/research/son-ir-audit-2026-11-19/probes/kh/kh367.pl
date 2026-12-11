our $g = "aa"; { no strict 'refs'; ${"g"} = "zz" } print "[$g]"; $g =~ s/z/y/; print "[$g]\n";
