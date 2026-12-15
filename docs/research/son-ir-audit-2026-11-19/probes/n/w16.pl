our $x = "a"; sub f { $x = wantarray ? "L" : "S"; "b" } $x = $x . f(); print "$x\n";
