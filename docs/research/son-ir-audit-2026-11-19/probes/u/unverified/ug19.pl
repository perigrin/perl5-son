use feature 'refaliasing'; no warnings; my @a = (1, 2); my @b = (3); \$a[0] = \$b[0]; $b[0] = 7; print "@a\n";
