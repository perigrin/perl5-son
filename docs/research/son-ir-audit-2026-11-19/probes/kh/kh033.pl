our $g = "abc"; my $c = 1; if ($c) { for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } } print "|\n";
