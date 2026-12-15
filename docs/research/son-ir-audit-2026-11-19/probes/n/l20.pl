our $x = "a"; sub f { local $x = "z"; "b" } $x = $x . f(); print "$x\n";
