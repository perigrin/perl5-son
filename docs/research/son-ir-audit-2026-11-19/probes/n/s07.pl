package P; my @a = ("b", "a"); my $c = sub { $a .= "."; 0 }; my @s = sort { $c->(); $a cmp $b } @a; print "[@a][@s]\n";
