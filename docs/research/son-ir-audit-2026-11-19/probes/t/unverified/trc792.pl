my $x = "a"; sub c { $x =~ /a/g; "c" } sub g { c(); join(",", map { $_ // "u" } @_) } print g(pos($x)), "\n";
