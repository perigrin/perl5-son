my @a = ('ab', 'cd'); my @o = map { substr($_, 1, 1, 'Q'); $_ } @a; print "[@o][@a]\n";
