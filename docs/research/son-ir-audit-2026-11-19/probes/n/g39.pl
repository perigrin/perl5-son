our $x = "a"; sub f { $x = "z"; "b" } $x = $x . (map { f() } 1)[0]; print "$x\n";
