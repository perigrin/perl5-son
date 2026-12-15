our $x = "a"; sub f { $x = "z"; "b" } my ($p, $q) = ($x, f()); print "$p$q\n";
