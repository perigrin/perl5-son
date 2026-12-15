our $x = "a"; sub f { $x = "z"; "b" } $x = lc($x . f()); print "$x\n";
