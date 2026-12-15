our $x = "a"; sub f { $x = "z"; "b" } $x = join($x, "1", f(), "2"); print "$x\n";
