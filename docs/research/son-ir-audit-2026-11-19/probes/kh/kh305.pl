sub first(&@) { my $c = shift; for (@_) { return $_ if $c->() } return undef } my @a = ('xa', 'b'); my $f = first { s/x// } @a; print "[$f][@a]\n";
