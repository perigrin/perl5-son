our $g = "aa"; sub f { $g =~ s/a/c/ } f(); $g =~ s/a/b/; print "[$g]|\n";
