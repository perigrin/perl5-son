my $x = "a"; sub c { $x =~ /a/g; "c" } print join(",", map { c(); $_ // "u" } pos($x)), "\n";
