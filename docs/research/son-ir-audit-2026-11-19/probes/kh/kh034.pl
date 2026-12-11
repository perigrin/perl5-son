our $g = "abc"; my $i = 0; while ($i++ < 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "|\n";
