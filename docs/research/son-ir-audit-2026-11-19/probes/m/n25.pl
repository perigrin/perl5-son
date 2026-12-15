my @a = ("b", "a"); sub f { for (@_) { $_ .= "." } } my @s = sort { f($a); $a cmp $b } @a; print "[@a][@s]\n";
