my @a = ('ab', 'cd'); my $n = grep { substr($_, 0, 1, '') } @a; print "[$n][@a]\n";
