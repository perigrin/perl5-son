package P; my @a = ("b", "a"); sub f { my $r = \$a; $$r .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";
