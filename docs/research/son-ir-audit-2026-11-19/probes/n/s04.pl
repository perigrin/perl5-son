package P::Q; my @a = (2, 1); sub f { $a *= 10 } my @s = sort { f(); $a <=> $b } @a; print "[@a][@s]\n";
