our $x = "a"; sub f { $x = "z"; "b" } $x = f() . $x; print "$x\n";
