our $g = "aa"; sub f { $g = "zz" } $g =~ s/a/b/; f(); $g =~ s/z/y/; print "[$g]|\n";
