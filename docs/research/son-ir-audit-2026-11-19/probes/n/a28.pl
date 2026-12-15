sub f { \@_ } my ($x, $y) = (1, 2); my $r = f($x, $y); $r->[1] = 5; print "$y\n";
