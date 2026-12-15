our $x = "a"; sub f { $x = "z"; "b" } my $s = $x . f() . $x; print "$s\n";
