our $x = "a"; sub f { $x } sub g { local $x; $x = "b"; f() } print g(), $x, "\n";
