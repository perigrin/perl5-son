sub first(&@) { my $c = shift; for (@_) { return $_ if $c->() } return undef } my @a = ('a', 'b'); my $f = first { $_ eq 'b' } @a; print "[$f][@a]\n";
