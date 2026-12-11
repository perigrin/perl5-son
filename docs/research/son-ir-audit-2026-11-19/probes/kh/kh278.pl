our $g = "aa"; sub f { $_[0] = "zz" } f($g); $g =~ s/z/y/; print "[$g]|\n";
