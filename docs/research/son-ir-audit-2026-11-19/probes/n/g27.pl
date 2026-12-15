our $x = "a"; sub f { $x = "z"; "b" } $x = $x . (f())[0]; print "$x\n";
