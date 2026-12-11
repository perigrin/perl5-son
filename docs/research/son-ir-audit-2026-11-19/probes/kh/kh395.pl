sub run { my $c = shift; for (1, 2) { &$c } } run(sub { print "[$_]" }); print "\n";
