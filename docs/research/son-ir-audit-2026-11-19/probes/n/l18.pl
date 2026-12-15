our $x = 1; sub v { $x * 10 } sub f { local $x = 2; v() } print f() + $x, "\n";
