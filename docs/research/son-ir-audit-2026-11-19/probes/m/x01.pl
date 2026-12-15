our $x = "a"; sub f { $x = "z"; "b" } $x .= f(); print "$x\n";
