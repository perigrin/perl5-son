our $x = "a"; sub f { $x = "z"; "b" } $x = join("-", $x, f()); print "$x\n";
