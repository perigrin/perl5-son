sub apply(&@) { my $c = shift; for (@_) { $c->() } return } my @a = ('a', 'b'); apply { s/a/A/ } @a; print "[@a]\n";
