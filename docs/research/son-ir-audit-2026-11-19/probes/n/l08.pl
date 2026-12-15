our $x = 1; sub f { local $x = 2; return $x } my $r = f(); print "$r $x\n";
