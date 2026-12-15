our $x = "a"; our $y; *y = \$x; sub f { $x = "z"; "b" } $y = $x . f(); print "$x\n";
