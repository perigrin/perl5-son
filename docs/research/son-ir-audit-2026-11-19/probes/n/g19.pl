our $x = "a"; sub f { $x = "z"; "b" } local $x = $x . f(); print "$x\n";
