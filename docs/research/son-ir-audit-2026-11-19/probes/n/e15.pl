our $x = 1; sub f { my $r = eval { $x = 2; die "z\n" }; $x + 1 } print f(), "\n";
