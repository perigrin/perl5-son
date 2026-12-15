our $x = "a"; $x = $x . eval { $x = "z"; "b" }; print "$x\n";
