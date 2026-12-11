our $g = "abc"; my @o = map { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; 0 } 1, 2; print "|\n";
