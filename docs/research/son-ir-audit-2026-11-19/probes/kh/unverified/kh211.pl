my @a = ('ab', 'cd'); substr($_, 0, 1) = 'W' for @a; print "[@a]\n";
