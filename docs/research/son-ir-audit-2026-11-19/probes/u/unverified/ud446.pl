my $x = "a"; sub f { join ",", map { $_ // "u" } @_ } print f(pos($x), $x =~ /a/g), "\n";
