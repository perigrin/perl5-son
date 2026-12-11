our $g = "aa"; sub f { $g = "zz" } f(); my $n = ($g =~ tr/z/y/); print "[$n$g]|\n";
