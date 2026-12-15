our $x = "a"; our $y; *y = \$x; sub f { $y = "z"; "b" } $x = $x . f(); print "$x\n";
