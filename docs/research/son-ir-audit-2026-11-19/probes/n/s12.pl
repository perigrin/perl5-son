my @a = ("b", "a"); { package P; sub f { $a .= "." } } my @s = sort { P::f(); $a cmp $b } @a; print "[@a][@s]\n";
