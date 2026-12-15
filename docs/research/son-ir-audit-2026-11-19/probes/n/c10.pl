our $x = 3; sub f { $x = 7; 1 } $x = $x - f(); print "$x\n";
