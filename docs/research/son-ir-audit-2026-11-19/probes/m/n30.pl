my @a = ("b", "a"); sub f { $_ .= "." for $a } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
