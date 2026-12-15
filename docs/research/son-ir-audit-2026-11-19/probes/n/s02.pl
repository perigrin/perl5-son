package P; my @a = ("b", "a"); sub cmpf { $a .= "."; $a cmp $b } my @s = sort cmpf @a; print "[@a][@s]\n";
