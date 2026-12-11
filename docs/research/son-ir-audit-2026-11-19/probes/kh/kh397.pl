my @a = ("b", "a"); sub inner { $a .= "." } sub outer { inner() } my @s = sort { outer(); $a cmp $b } @a; print "[@a][@s]\n";
