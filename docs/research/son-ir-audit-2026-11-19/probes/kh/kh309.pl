sub mymap(&@) { my $c = shift; my @r; push @r, $c->() for @_; return @r } my @a = (1, 2); my @m = mymap { $_ *= 2 } @a; print "[@m][@a]\n";
