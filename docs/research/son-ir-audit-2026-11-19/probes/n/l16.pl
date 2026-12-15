our $x = 1; my $c = sub { $x }; { local $x = 4; print $c->() } print $x, "\n";
