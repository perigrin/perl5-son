my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { my $r = \$_[0]; $$r .= "." } my @s = sort { f($a); $a cmp $b } @a; print "[@a][@s]\n";
