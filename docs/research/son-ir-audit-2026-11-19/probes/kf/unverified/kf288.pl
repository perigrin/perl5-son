my %h = (a => 'ab', b => 'cd'); substr($_, 0, 1, 'Q') for @h{qw(a b)}; print "[$h{a}$h{b}]\n";
