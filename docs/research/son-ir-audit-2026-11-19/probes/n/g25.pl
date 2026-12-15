our $x = "a"; sub f { $_[0] = "z"; "b" } $x = $x . f($x); print "$x\n";
