our $x = "a"; sub f { $x = "z"; "b" } my $y = sprintf("%s%s", $x, f()); print "$y\n";
