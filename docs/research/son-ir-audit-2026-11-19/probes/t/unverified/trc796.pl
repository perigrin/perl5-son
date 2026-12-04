my $x = "a"; sub c { $x =~ /a/g; "c" } print join(",", map { $_ // "u" } pos($x), c()), "\n";
