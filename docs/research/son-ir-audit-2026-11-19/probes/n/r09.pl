our $x = 1; sub f { $x++ } my $s = $x . f() . $x; print "$s\n";
