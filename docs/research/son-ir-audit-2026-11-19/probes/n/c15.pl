our @a = (1, 2); sub f { push @a, 3; "x" } my $y = "@a" . f(); print "$y\n";
