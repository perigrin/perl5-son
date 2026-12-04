my $x = "a1"; my $g = sub { $x = "b2"; join(",", map { $_ // "u" } @_) }; print $g->(($x =~ /(\d)/)), "\n";
