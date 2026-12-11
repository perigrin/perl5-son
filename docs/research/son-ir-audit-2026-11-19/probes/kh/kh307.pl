sub mygrep(&@) { my $c = shift; my @r; for (@_) { push @r, $_ if $c->() } return @r } my @a = (1, 2, 3); my @g = mygrep { $_++ % 2 } @a; print "[@g][@a]\n";
