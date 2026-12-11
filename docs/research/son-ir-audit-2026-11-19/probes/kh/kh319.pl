my @a = ('b', 'a'); sub bump { $a .= '.' } my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";
