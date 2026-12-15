package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
