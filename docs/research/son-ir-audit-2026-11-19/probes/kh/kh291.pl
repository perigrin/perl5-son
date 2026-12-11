our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; my $n = () = $g =~ /b/g; print "[$n]"; } print "|\n";
