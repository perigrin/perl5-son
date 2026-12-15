our @a = (1); my $r = \@a; my $y = $a[0] + ($r->[0] = 5); print "$y\n";
