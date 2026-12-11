sub run { my $c = shift; my @r = map { $c->() } 1, 2; print "[@r]" } run(sub { $_ * 3 }); print "\n";
