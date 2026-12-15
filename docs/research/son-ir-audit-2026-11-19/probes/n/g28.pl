our $x = "a"; sub f { $x = "z"; "b" } $x = $x . scalar(f()); print "$x\n";
