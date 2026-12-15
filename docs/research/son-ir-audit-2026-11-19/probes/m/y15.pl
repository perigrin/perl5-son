my @a = ("b", "a"); my @s; { package P; sub f { $a .= "." } @s = sort { f(); $a cmp $b } @a } print "[@a][@s]\n";
