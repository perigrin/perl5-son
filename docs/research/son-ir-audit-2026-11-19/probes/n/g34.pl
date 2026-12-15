our $x = "a"; sub f { $x = "z"; "b" } $x = $x . (1 ? f() : ""); print "$x\n";
