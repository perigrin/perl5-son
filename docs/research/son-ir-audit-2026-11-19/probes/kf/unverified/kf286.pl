sub g { substr($_[0], 0, 1, 'Q') } my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { g($e) } print "[$h{a}$h{b}]\n";
