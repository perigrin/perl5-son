our $x = "a"; sub f { $x = "z"; "b" } $x = $x . f() . "c"; print "$x\n";
