my @a = ("bb", "a"); sub cut { chop $a if length $a > 1 } my @s = sort { cut(); $a cmp $b } @a; print "[@a][@s]\n";
