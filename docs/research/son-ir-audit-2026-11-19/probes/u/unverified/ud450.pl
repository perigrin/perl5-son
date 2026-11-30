my $x = "a"; my $s = join ",", map { $_ // "u" } pos($x), do { $x =~ /a/g; "d" }; print "$s\n";
