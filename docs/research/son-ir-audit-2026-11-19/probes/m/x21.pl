package P; my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($a) } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
