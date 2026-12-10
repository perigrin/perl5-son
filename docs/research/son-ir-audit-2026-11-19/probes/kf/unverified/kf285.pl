my %h = (a => 'ab', b => 'cd'); for (@h{qw(a b)}) { substr($_, 0, 1, 'Q') if 1; print "[$_]" } print "\n";
