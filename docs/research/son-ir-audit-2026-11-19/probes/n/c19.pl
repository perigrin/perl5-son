our $x = 0; sub f { $x = 1; 7 } $x ||= f(); print "$x\n";
