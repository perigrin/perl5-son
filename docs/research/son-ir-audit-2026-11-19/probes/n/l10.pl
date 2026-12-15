our $x = 1; sub f { $x = 7 } { local $x = 2; f() } print "$x\n";
