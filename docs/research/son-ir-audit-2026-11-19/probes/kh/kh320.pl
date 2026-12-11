my @a = ('b', 'a'); sub bumpb { $b .= '.'; 0 } my @s = sort { bumpb() || $a cmp $b } @a; print "[@a][@s]\n";
