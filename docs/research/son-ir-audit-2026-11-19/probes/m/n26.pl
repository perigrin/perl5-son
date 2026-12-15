package N { sub bump { $_[0] .= "." } } my @a = ("b", "a"); my @s = sort { N::bump($a); $a cmp $b } @a; print "[@a][@s]\n";
