sub g { substr($_[0], 0, 1, 'Q') } my $x = 'ab'; g($x); print "[$x]\n";
