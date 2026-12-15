our $x = "a"; sub f { no strict "refs"; ${"main::x"} = "z"; "b" } $x = $x . f(); print "$x\n";
