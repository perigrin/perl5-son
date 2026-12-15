package P; my @a = (2, 1); sub cmpf { $a <=> $b } sub g { my @s = sort cmpf @_; "@s" } print g(@a), "\n";
