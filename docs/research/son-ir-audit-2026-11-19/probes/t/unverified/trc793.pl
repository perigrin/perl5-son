my $x = "a"; sub c { $x =~ /a/g; "c" } sub g { join(",", map { $_ // "u" } @_) } print g(pos($x), c()), "\n";
