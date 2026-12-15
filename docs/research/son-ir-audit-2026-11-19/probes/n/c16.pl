our $x = 1; sub f { $x = 10; 2 } $x *= f(); print "$x\n";
