our $x = "a"; $x = $x . do { $x = "z"; "b" }; print "$x\n";
