my %h = (a => 'ab', b => 'cd'); my @o = map { substr($_, 0, 1, 'Q'); $_ } @h{qw(a b)}; print "[@o][$h{a}$h{b}]\n";
