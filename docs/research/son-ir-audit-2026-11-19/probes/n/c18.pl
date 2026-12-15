our $x = "a"; sub f { $x = "z"; "b" } $x = reverse($x . f()); print "$x\n";
