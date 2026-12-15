our $x = "a"; sub f { $x = "z"; "a" } my $y = $x eq f() ? "eq" : "ne"; print "$y\n";
