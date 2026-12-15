package P; my @a = ("b", "a"); sub f { $main::a .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
