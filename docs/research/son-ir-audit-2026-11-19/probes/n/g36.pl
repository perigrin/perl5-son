our $x = "a"; sub f { $x = "z"; "b" } $x = $x . join("", f()); print "$x\n";
