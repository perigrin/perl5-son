my @a = ("b", "a"); my $f = sub { $a .= "." }; my @s = sort { $f->(); $a cmp $b } @a; print "[@a][@s]\n";
