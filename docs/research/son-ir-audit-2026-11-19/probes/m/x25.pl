package Q { sub f { $main::a .= "." } } my @a = ("b", "a"); my @s = sort { Q::f(); $a cmp $b } @a; print "[@a][@s]\n";
