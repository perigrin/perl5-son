our $g = "abc"; for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "|\n";
