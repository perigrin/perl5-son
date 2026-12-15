our $x = "a"; sub f { $x = "z"; "b" } my $y = "$x-" . f(); print "$y\n";
