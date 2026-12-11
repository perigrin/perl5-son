sub run { my $c = shift; $c->() for 1, 2 } run(sub { print "[$_]" }); print "\n";
