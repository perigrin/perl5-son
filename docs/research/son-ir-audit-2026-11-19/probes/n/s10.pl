package P; my @a = ("b", "a"); sub f { local $a = "q"; 1 } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
