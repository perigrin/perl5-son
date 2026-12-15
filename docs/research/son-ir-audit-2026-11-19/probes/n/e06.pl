our $x = "a"; sub f { $x .= "b"; die "d\n" } my $r = eval { $x . f() }; print defined $r ? "d" : "u", " $x\n";
