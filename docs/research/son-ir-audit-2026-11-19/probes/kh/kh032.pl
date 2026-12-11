our $g = "abc"; my $c = 1; for my $i (1, 2) { if ($c) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } } print "|\n";
