sub f { @_ = (); $_[0] = 3 } my $x = 1; f($x); print "$x\n";
