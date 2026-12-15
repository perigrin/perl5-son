package P; my @a = ("b", "a"); sub g { $_[0] = "z" } sub f { g(@_) } my @s = sort { f($b); $a cmp $b } @a; print "[@a][@s]\n";
