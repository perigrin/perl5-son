sub f { my $r = \@_; $r->[0] = 4 } my $x = 1; f($x); print "$x\n";
