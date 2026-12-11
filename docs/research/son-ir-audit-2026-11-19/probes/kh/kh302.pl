sub apply(&@) { my $c = shift; $c->() for @_; return } my @a = ('a', 'b'); my $k = 1; if ($k) { apply { $_ .= '!' } @a } print "[@a]\n";
