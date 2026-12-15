package P; my @a = ("b", "a"); sub f { $_[0] .= "." } my @s = sort { f($a); $a cmp $b } @a; print "[@a][@s]\n";
