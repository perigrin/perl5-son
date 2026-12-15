package P; my @a = ("b", "a"); sub cmpf { $a cmp $b } my @s = sort cmpf @a; print "@s\n";
