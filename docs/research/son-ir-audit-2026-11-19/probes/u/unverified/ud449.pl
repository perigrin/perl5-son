my $x = "a"; sub g { $x =~ /a/g; join ",", map { $_ // "u" } @_ } print g(pos($x)), "\n";
