sub run { my $c = shift; my @a = ("a", "b"); $c->() for @a; print "[@a]" } run(sub { $_ .= "!" }); print "\n";
