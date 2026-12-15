our $x = "a"; sub g { $x .= "c"; $x } sub f { local $x = $x . "b"; g() } print f(), " $x\n";
