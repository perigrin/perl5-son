our $x = "a"; sub f { $x = "z"; "b" } $x = $x . sprintf("%s", f()); print "$x\n";
