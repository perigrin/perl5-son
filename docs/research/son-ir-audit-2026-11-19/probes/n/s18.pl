package P; sub f { $b .= "." } my @a = ("b", "a"); my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
