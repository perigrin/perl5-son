our $x = 2; sub f { $x = 10; 2 } $x = $x ** f(); print "$x\n";
