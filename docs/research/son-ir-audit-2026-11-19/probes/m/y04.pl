our $x = "a"; sub f { $x = "z"; "b" } sub t { $x = $x . f(); $x } print t(), "\n";
