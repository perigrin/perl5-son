my %h = (a => 'ab', b => 'cd'); for (@h{qw(a b)}) { substr($_, 0, 1, 'Q'); print "[$_]" } print "[$h{a}$h{b}]\n";
