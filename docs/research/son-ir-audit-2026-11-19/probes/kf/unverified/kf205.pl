my %h = (a => 'ab', b => 'cd'); map { substr($_, 0, 1) = 'Q' } @h{qw(a b)}; print "[$h{a}$h{b}]\n";
