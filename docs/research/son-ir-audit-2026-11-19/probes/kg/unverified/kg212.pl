our $g = "xx"; for my $i (1) { print "[", ($g =~ s/x/y/), "]"; } print "[$g]|\n";
