our $x = "a"; sub f { $x = "z"; die "d\n" } eval { $x .= f() }; print "$x\n";
