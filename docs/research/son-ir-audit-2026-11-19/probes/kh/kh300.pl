sub apply(&@) { my $c = shift; $c->() for @_; return } my @a = ('a', 'b'); apply { $_ .= '!' } @a; print "[@a]\n";
