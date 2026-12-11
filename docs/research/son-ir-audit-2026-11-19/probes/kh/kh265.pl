$_ = "abc"; for my $i (1, 2) { my $n = tr/a-c/A-C/; print "[$n$_]"; } print "|\n";
