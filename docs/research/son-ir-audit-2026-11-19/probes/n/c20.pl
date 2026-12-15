our $x; sub f { $x = 9; 7 } $x //= f(); print "$x\n";
