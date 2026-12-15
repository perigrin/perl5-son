our $x = "a"; sub f { $x = "z"; "b" } sub g { return $x . f() } print g(), "\n";
