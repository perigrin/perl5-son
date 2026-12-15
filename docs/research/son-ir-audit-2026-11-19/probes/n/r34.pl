our $x = "a"; sub f { $x = "z"; "b" } my $y = join("", map { $_ } $x, f()); print "$y\n";
