our $x = "a"; sub f { $x = "z"; "b" } $x = uc($x) . f(); print "$x\n";
