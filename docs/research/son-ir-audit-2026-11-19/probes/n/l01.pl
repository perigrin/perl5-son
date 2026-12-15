our $x = 1; sub f { $x } sub g { local $x = 2; f() } print g(), $x, "\n";
