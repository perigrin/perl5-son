my $i = 0; my @a = (1, 2, 3); while (my $x = shift @a) { $i += $x; push @a, 9 if $x == 1 } print "$i\n";
