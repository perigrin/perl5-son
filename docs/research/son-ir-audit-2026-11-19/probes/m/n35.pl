my @a = (1, 2, 3); my @r; for my $x (@a) { push @r, $a[0]; $x = 0 } print "@r|@a\n";
