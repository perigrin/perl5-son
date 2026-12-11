our ($x, $y); sub bump { $::a .= "." } my @a = ("b", "a"); my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";
