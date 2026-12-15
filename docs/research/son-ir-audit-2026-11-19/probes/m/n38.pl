sub f { shift; $_[0] = 3 } my $x = 1; f(0, $x); print "$x\n";
