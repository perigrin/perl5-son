our $g = "aa"; sub f { $g = "zz" } f(); $g =~ s/z/y/; print "[$g]|\n";
