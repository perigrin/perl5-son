my $x = "a"; sub c { $x =~ /a/g; "c" } sub f { join ",", map { $_ // "u" } @_ } print f(pos($x), c()), "\n";
