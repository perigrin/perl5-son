package P; my @a = (2, 1); sub f { our $a; $a++ } my @s = sort { f(); $a <=> $b } @a; print "[@a][@s]\n";
