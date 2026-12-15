my @a = ("b", "a"); sub g { $_[0] =~ s/$/./ } sub f { g(@_) } my @s = sort { f($a, $b); $a cmp $b } @a; print "[@a][@s]\n";
