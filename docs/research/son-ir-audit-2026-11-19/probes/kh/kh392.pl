sub run { my $c = shift; my @r = grep { $c->() } 1, 2, 3; print "[@r]" } run(sub { $_ % 2 }); print "\n";
